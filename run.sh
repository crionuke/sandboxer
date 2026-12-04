#!/usr/bin/env bash

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
TARGET_DIR="$(pwd -P)"
HOME_DIR="$(cd "${HOME}" && pwd -P)"
CACHE_DIR="${XDG_CACHE_HOME:-${HOME_DIR}/.cache}/sandboxer"
KITS_DIR="${CACHE_DIR}/kits"
DATA_DIR="${XDG_DATA_HOME:-${HOME_DIR}/.local/share}/sandboxer"
PROJECTS_DIR="${DATA_DIR}/projects"
SANDBOX_KITS_DIR="${DATA_DIR}/kits"
DEFAULT_KIT=personal
ADMIN_KEYS=(ADMIN_TG_BOT_TOKEN ADMIN_TG_CHAT_ID)
KIT=""
COMMAND=""
ARGS=()
NAME=""
REGISTERED_MCP_SERVERS=""

usage() {
    cat <<'USAGE'
Usage: run.sh [--kit <kit>] [project folder] claude [claude arguments]
       run.sh [--kit <kit>] [project folder] bash [bash arguments]

The kits are the folders of kits/ with a kit.yaml, for example personal and bedrock.
A new sandbox gets the kit personal if you give no kit. A sandbox keeps its kit.
The default project folder is the current folder.
USAGE
}

die() {
    echo "Error: $*" >&2
    exit 1
}

sandbox_name() {
    local PARENT="${TARGET_DIR%/*}"
    echo "${PARENT##*/}/${TARGET_DIR##*/}" | sed -E 's/[^A-Za-z0-9.-]/-/g; s/^[^A-Za-z0-9]+//'
}

add_mcp_server() {
    grep -qxF -e "$1" <<<"${REGISTERED_MCP_SERVERS}" && return 0
    echo "Registering the MCP server $1 in the MCP gateway of sbx"
    sbx mcp add "$@" || echo "Warning: sbx mcp add $1 failed." >&2
}

# shellcheck disable=SC2016
register_mcp_servers() {
    if ! REGISTERED_MCP_SERVERS="$(sbx mcp ls | awk 'NR > 1 { print $1 }')"; then
        echo "Warning: sbx mcp ls failed; run.sh registers no MCP server." >&2
        return 0
    fi
    add_mcp_server context7 --url https://mcp.context7.com/mcp --header 'Authorization: Bearer ${api-key}'
}

make_sandbox() {
    local COMMIT KIT_DIR PROJECTS="${PROJECTS_DIR}/${NAME}"
    COMMIT="$(git -C "${REPO_DIR}" rev-parse HEAD)"
    KIT_DIR="${KITS_DIR}/sandboxer-${KIT}-${COMMIT:0:12}"
    if [[ ! -f "${KIT_DIR}/kit.yaml" ]]; then
        echo "Staging the kit ${KIT} of ${COMMIT} in ${KIT_DIR}"
        mkdir -p "${KITS_DIR}"
        find "${KITS_DIR}" -mindepth 1 -maxdepth 1 ! -name "sandboxer-*-${COMMIT:0:12}" -exec rm -rf {} +
        rm -rf "${KIT_DIR}.tmp"
        bash "${REPO_DIR}/kits/stage.sh" "${KIT_DIR}.tmp" "${COMMIT}" "${KIT}" || { rm -rf "${KIT_DIR}.tmp"; exit 1; }
        mv "${KIT_DIR}.tmp" "${KIT_DIR}"
    fi
    mkdir -p "${PROJECTS}" "${SANDBOX_KITS_DIR}"
    echo "Making the sandbox ${NAME} with the kit ${KIT}"
    sbx create --name "${NAME}" "${KIT_DIR}" "${TARGET_DIR}" "${PROJECTS}:/home/agent/.claude/projects"
    echo "${KIT}" >"${SANDBOX_KITS_DIR}/${NAME}"
}

parse_args() {
    if [[ "${1:-}" == --kit ]]; then
        [[ "${2:-}" =~ ^[a-z][a-z0-9-]*$ && "$2" != common && -f "${REPO_DIR}/kits/${2}/kit.yaml" ]] ||
            die "${2:-<none>} is not a kit. The kits are the folders of kits/ with a kit.yaml."
        KIT="$2"
        shift 2
    fi
    case "${1:-}" in
        "" | -h | --help) usage && exit 0 ;;
        claude | bash) ;;
        *)
            [[ -d "$1" ]] || die "$1 is not a command or a project folder. Run run.sh --help."
            TARGET_DIR="$(CDPATH='' cd -- "$1" && pwd -P)"
            shift
            ;;
    esac
    [[ "${1:-}" == claude || "${1:-}" == bash ]] ||
        die "give the command claude or bash: run.sh [project folder] claude|bash."
    COMMAND="$1"
    shift
    ARGS=("$@")
}

check_project_folder() {
    local DIR
    [[ "${TARGET_DIR}" == "${HOME_DIR}"/* ]] ||
        die "${TARGET_DIR} is not in the home folder ${HOME_DIR}. Give a project folder in the home folder."
    for DIR in "${REPO_DIR}" "${CACHE_DIR}" "${DATA_DIR}"; do
        [[ "${TARGET_DIR}/" != "${DIR}/"* && "${DIR}/" != "${TARGET_DIR}/"* ]] ||
            die "the project folder ${TARGET_DIR} and ${DIR} overlap, so the sandbox could change ${DIR}."
    done
}

log_commit() {
    echo "Sandboxer commit: $(git -C "${REPO_DIR}" log -1 --format='%h %s (%cd)' --date=short)" >&2
}

start_sandbox() {
    local SANDBOX_KIT=""
    if grep -qxF -e "${NAME}" <<<"$(sbx ls -q)"; then
        [[ ! -f "${SANDBOX_KITS_DIR}/${NAME}" ]] || SANDBOX_KIT="$(<"${SANDBOX_KITS_DIR}/${NAME}")"
        [[ -z "${KIT}" || -z "${SANDBOX_KIT}" || "${KIT}" == "${SANDBOX_KIT}" ]] ||
            die "the sandbox ${NAME} has the kit ${SANDBOX_KIT}, not ${KIT}. Remove it with sbx rm --force ${NAME} to change the kit."
    else
        KIT="${KIT:-${DEFAULT_KIT}}"
        make_sandbox
    fi
    sbx run --detach --name "${NAME}"
}

open_session() {
    local KEY EXEC=(sbx exec -i)
    [[ ! -t 0 ]] || EXEC+=(-t)
    for KEY in "${ADMIN_KEYS[@]}"; do
        [[ -z "${!KEY:-}" ]] || EXEC+=(-e "${KEY}=${!KEY}")
    done
    EXEC+=(-u 1000 --workdir "${TARGET_DIR}" "${NAME}")
    [[ "${COMMAND}" == bash ]] && exec "${EXEC[@]}" bash -l ${ARGS[@]+"${ARGS[@]}"}
    # shellcheck disable=SC2016
    exec "${EXEC[@]}" bash -lc 'PATH="${HOME}/.local/bin:${PATH}" exec claude --dangerously-skip-permissions "$@"' \
        claude ${ARGS[@]+"${ARGS[@]}"}
}

main() {
    parse_args "$@"
    check_project_folder
    log_commit
    NAME="$(sandbox_name)"
    [[ "${COMMAND}" != claude ]] || register_mcp_servers
    start_sandbox
    open_session
}

main "$@"
