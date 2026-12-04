#!/usr/bin/env bash

set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/harness.sh"

FAKE_HOME="${WORK_DIR}/home"
mkdir -p "${FAKE_HOME}/Projects/owner/ws" "${WORK_DIR}/outside"
FAKE_HOME="$(cd "${FAKE_HOME}" && pwd -P)"
OUTSIDE_DIR="$(cd "${WORK_DIR}/outside" && pwd -P)"
PROJECTS="${FAKE_HOME}/Projects"
TARGET="${PROJECTS}/owner/ws"
export CALLS="${WORK_DIR}/calls" MCP_CALLS="${WORK_DIR}/mcp_calls" HEAD_COMMIT=c1

fake_bin git <<'GIT'
#!/usr/bin/env bash
case "$*" in
    *" log -1 "*) echo "${HEAD_COMMIT} subject (2026-12-03)" ;;
    *" rev-parse HEAD") echo "${HEAD_COMMIT}" ;;
esac
GIT

run() {
    : >"${CALLS}"
    (cd "${DIR:-${TARGET}}" && env HOME="${FAKE_HOME}" \
        bash "${SCRIPT:-${REPO_DIR}/run.sh}" "$@" >"${WORK_DIR}/output" 2>&1) \
        || echo -n "exit ${?};"
    tr '\n' ';' <"${CALLS}"
}

BROKEN_CLONE="${OUTSIDE_DIR}/broken-clone"
mkdir -p "${BROKEN_CLONE}"
cp "${REPO_DIR}/run.sh" "${BROKEN_CLONE}/"

CACHE="${FAKE_HOME}/.cache/sandboxer"
KITS="${CACHE}/kits"
unset ADMIN_TG_BOT_TOKEN ADMIN_TG_CHAT_ID
fake_bin sbx <<SBX
#!/usr/bin/env bash
case "\$1 \$2" in
    "ls -q")
        printf '%s\n' \${FAKE_SANDBOXES:-}
        exit 0
        ;;
    "mcp ls")
        [[ -z "\${MCP_LS_FAILS:-}" ]] || exit 1
        echo "  NAME          TRANSPORT     STATUS         GATEWAY                 DETAIL"
        for SERVER in \${FAKE_MCP_SERVERS-context7}; do
            echo "  \${SERVER}   remote http"
        done
        exit 0
        ;;
    "mcp add")
        echo "sbx \$*" >>"${MCP_CALLS}"
        [[ -z "\${MCP_ADD_FAILS:-}" ]]
        exit
        ;;
    "create --name")
        [[ -f "\$4/kit.yaml" && -f "\$4/rootfs/etc/claude-code/CLAUDE.md" ]] && echo "kit staged" >>"${CALLS}"
        ;;
esac
echo "sbx \$*" >>"${CALLS}"
SBX
DATA="${FAKE_HOME}/.local/share/sandboxer"
MOUNTS="${DATA}/projects/owner-ws:/home/agent/.claude/projects"
START_CALL="sbx run --detach --name owner-ws;"
CREATE_CALL="kit staged;sbx create --name owner-ws ${KITS}/sandboxer-personal-c1 ${TARGET} ${MOUNTS};${START_CALL}"
# shellcheck disable=SC2016
CLAUDE_SCRIPT='PATH="${HOME}/.local/bin:${PATH}" exec claude --dangerously-skip-permissions "$@"'
CLAUDE_CALL="sbx exec -i -u 1000 --workdir ${TARGET} owner-ws bash -lc ${CLAUDE_SCRIPT} claude"
BASH_CALL="sbx exec -i -u 1000 --workdir ${TARGET} owner-ws bash -l"

expect_equals "${CREATE_CALL}${CLAUDE_CALL};" "$(run claude)" \
    "run.sh claude stages the kit, makes the sandbox owner-ws from it with sbx create, starts it and starts Claude with sbx exec"
expect_equals "personal" "$(cat "${DATA}/kits/owner-ws")" "run.sh keeps the kit of the new sandbox"
[[ -d "${DATA}/projects/owner-ws" ]] || fail "run.sh makes the projects folder of the sandbox on the host before it mounts it"
expect_equals "755" "$(stat -c %a "${KITS}/sandboxer-personal-c1" 2>/dev/null || stat -f %Lp "${KITS}/sandboxer-personal-c1")" "all users can read the kit folder"
expect_contains "$(cat "${WORK_DIR}/output")" "Sandboxer commit: c1 subject (2026-12-03)" \
    "run.sh logs the commit of the install clone that it runs from"
expect_equals "${CREATE_CALL}${CLAUDE_CALL} --resume -p hi;" "$(run claude --resume -p hi)" \
    "run.sh claude gives Claude the arguments"
expect_equals "${START_CALL}${CLAUDE_CALL} --resume;" \
    "$(HEAD_COMMIT=c2 FAKE_SANDBOXES="other owner-ws" run claude --resume)" "run.sh claude only starts the sandbox of the project when it exists, also for a new commit"
[[ ! -e "${KITS}/sandboxer-personal-c2" ]] || fail "run.sh does not stage the kit for a sandbox that exists"
expect_contains "$(HEAD_COMMIT=c2 run claude)" "sbx create --name owner-ws ${KITS}/sandboxer-personal-c2 " \
    "run.sh claude makes the sandbox with the kit of the new commit after the user removes it"
[[ ! -e "${KITS}/sandboxer-personal-c1" ]] || fail "run.sh claude removes the kits of other commits"
LONG_COMMIT=0c8c77052200525a65218f4abcc56e71d2254b85
expect_contains "$(HEAD_COMMIT="${LONG_COMMIT}" run claude)" "sbx create --name owner-ws ${KITS}/sandboxer-personal-0c8c77052200 " \
    "run.sh names the kit after the first 12 characters of the commit"
expect_equals "commit ${LONG_COMMIT}" "$(head -1 "${KITS}/sandboxer-personal-0c8c77052200/rootfs/etc/claude-code/sandboxer/version")" \
    "the version file of the kit has the full commit"
expect_contains "$(ADMIN_TG_BOT_TOKEN=test-token ADMIN_TG_CHAT_ID=-100 run claude)" \
    "sbx exec -i -e ADMIN_TG_BOT_TOKEN=test-token -e ADMIN_TG_CHAT_ID=-100 -u 1000 --workdir ${TARGET} owner-ws bash -lc" \
    "run.sh claude gives the Telegram keys to Claude as environment variables"
expect_contains "$(ADMIN_TG_CHAT_ID=-200 run bash)" "sbx exec -i -e ADMIN_TG_CHAT_ID=-200 -u 1000 --workdir" \
    "run.sh bash gives only the Telegram keys that are set"

# shellcheck disable=SC2016
expect_equals 'sbx mcp add context7 --url https://mcp.context7.com/mcp --header Authorization: Bearer ${api-key};' \
    "$(: >"${MCP_CALLS}" && FAKE_MCP_SERVERS="other" run claude >/dev/null && tr '\n' ';' <"${MCP_CALLS}")" \
    "run.sh claude registers in the MCP gateway of sbx each MCP server of run.sh that sbx mcp ls does not list"
: >"${MCP_CALLS}"
run claude >/dev/null
expect_equals "" "$(cat "${MCP_CALLS}")" "run.sh claude registers no MCP server when sbx mcp ls lists all of them"
: >"${MCP_CALLS}"
FAKE_MCP_SERVERS="" run bash -c true >/dev/null
expect_equals "" "$(cat "${MCP_CALLS}")" "run.sh bash registers no MCP server: an OAuth registration can open the browser"
expect_contains "$(MCP_ADD_FAILS=1 FAKE_MCP_SERVERS="" run claude && cat "${WORK_DIR}/output")" "sbx mcp add context7 failed" \
    "run.sh claude warns and goes on when sbx mcp add fails"
: >"${MCP_CALLS}"
expect_contains "$(MCP_LS_FAILS=1 run claude && cat "${WORK_DIR}/output")" "sbx mcp ls failed" \
    "run.sh claude warns and goes on when sbx mcp ls fails"
expect_equals "" "$(cat "${MCP_CALLS}")" "run.sh claude registers no MCP server when sbx mcp ls fails"

expect_equals "exit 1;" "$(HEAD_COMMIT=c9 SCRIPT="${BROKEN_CLONE}/run.sh" run claude)" \
    "run.sh claude stops when it cannot stage the kit for a new sandbox"
expect_contains "$(HEAD_COMMIT=c9 SCRIPT="${BROKEN_CLONE}/run.sh" FAKE_SANDBOXES=owner-ws run claude)" "${CLAUDE_CALL}" \
    "run.sh claude does not stage the kit for a sandbox that exists"
expect_equals "" "$(find "${KITS}" -mindepth 1 -maxdepth 1 -name "sandboxer-*-c9*")" "run.sh claude removes a failed stage"

mkdir -p "${PROJECTS}/my_org/my.repo"
expect_contains "$(DIR="${PROJECTS}/my_org/my.repo" run claude)" "sbx create --name my-org-my.repo " \
    "run.sh claude makes a valid sandbox name from the project folder"
mkdir -p "${FAKE_HOME}/_work/a/b/repo"
expect_contains "$(DIR="${FAKE_HOME}/_work/a" run b/repo bash)" "sbx create --name b-repo " \
    "run.sh names the sandbox after the last two folders of the path"
expect_contains "$(DIR="${FAKE_HOME}/_work" run a bash)" "sbx create --name work-a " \
    "run.sh removes the characters before the first letter or digit of the sandbox name"
expect_equals "exit 1;" "$(run "${OUTSIDE_DIR}" claude)" "run.sh stops when the project folder is out of the home folder"
expect_contains "$(cat "${WORK_DIR}/output")" "${OUTSIDE_DIR} is not in the home folder" \
    "run.sh names the project folder out of the home folder"
expect_contains "$(DIR="${OUTSIDE_DIR}" run "${PROJECTS}/my_org/my.repo" claude)" \
    "sbx create --name my-org-my.repo ${KITS}/sandboxer-personal-c1 ${PROJECTS}/my_org/my.repo " \
    "run.sh makes the sandbox of the project folder that it gets"
expect_contains "$(DIR="${PROJECTS}" run my_org/my.repo bash)" "sbx exec -i -u 1000 --workdir ${PROJECTS}/my_org/my.repo my-org-my.repo bash -l" \
    "run.sh bash takes a project folder relative to the current folder"
expect_equals "exit 1;" "$(run "${PROJECTS}/no/repo" claude)" "run.sh stops when the project folder does not exist"
expect_contains "$(cat "${WORK_DIR}/output")" "${PROJECTS}/no/repo is not a command or a project folder" \
    "run.sh names the project folder that does not exist"
expect_equals "exit 1;" "$(run "${TARGET}")" "run.sh stops when no command follows the project folder"
expect_contains "$(cat "${WORK_DIR}/output")" "give the command claude or bash" \
    "run.sh asks for the command after the project folder"
expect_equals "exit 1;" "$(run --unknown claude)" "run.sh stops on an unknown option"
for KIT in unknown common ""; do
    expect_equals "exit 1;" "$(run --kit ${KIT:+"${KIT}"} claude)" "run.sh refuses the kit '${KIT}'"
done
expect_contains "$(cat "${WORK_DIR}/output")" "is not a kit" "run.sh names the kit that it refuses"
expect_equals "${CREATE_CALL}${BASH_CALL};" "$(run bash)" "run.sh bash makes the sandbox as run.sh claude, then opens a Bash login shell as agent and does not \
start Claude; with no terminal on stdin it gives no -t"
expect_equals "${START_CALL}${BASH_CALL};" "$(FAKE_SANDBOXES=owner-ws run bash)" \
    "run.sh bash starts the sandbox that exists and opens Bash in it"
expect_contains "$(run bash -c 'git status')" "${BASH_CALL} -c git status;" "run.sh bash gives the arguments after bash to Bash"
expect_contains "$(run claude -p --unknown)" "${CLAUDE_CALL} -p --unknown;" "run.sh claude gives each argument after claude to Claude"
expect_equals "exit 1;" "$(run resume)" "run.sh stops when the command is not claude or bash"
expect_contains "$(cat "${WORK_DIR}/output")" "resume is not a command or a project folder." \
    "run.sh names the unknown command"

INSTALL="${PROJECTS}/sandboxer"
mkdir -p "${INSTALL}/kits"
cp "${REPO_DIR}/run.sh" "${INSTALL}/"
expect_equals "exit 1;" "$(SCRIPT="${INSTALL}/run.sh" DIR="${PROJECTS}" run claude)" \
    "run.sh stops when the install clone is in the project folder"
expect_contains "$(cat "${WORK_DIR}/output")" "the project folder ${PROJECTS} and ${INSTALL} overlap" \
    "run.sh names the install clone and the project folder that overlap"
expect_equals "exit 1;" "$(SCRIPT="${INSTALL}/run.sh" DIR="${INSTALL}/kits" run claude)" \
    "run.sh stops when the project folder is in the install clone"
expect_equals "exit 1;" "$(run "${FAKE_HOME}/.cache" claude)" "run.sh stops when the project folder contains the cache of run.sh"
mkdir -p "${DATA}/projects/owner-ws"
expect_equals "exit 1;" "$(run "${DATA}/projects/owner-ws" claude)" \
    "run.sh stops when the project folder is in the data folder of run.sh"
expect_equals "exit 1;" "$(DIR="${FAKE_HOME}" run claude)" "run.sh stops in the home folder"
expect_contains "$(cat "${WORK_DIR}/output")" "is not in the home folder" "run.sh asks for a project folder"
expect_equals "exit 1;" "$(run "${FAKE_HOME%/*}" claude)" "run.sh stops in a parent of the home folder"
expect_equals "exit 1;" "$(run / claude)" "run.sh stops in the root folder"
rm -rf "${DATA}/kits"
BEDROCK_CREATE="kit staged;sbx create --name owner-ws ${KITS}/sandboxer-bedrock-c1 ${TARGET} ${MOUNTS};${START_CALL}"
expect_equals "${BEDROCK_CREATE}${CLAUDE_CALL};" "$(run --kit bedrock claude)" \
    "run.sh --kit bedrock makes the sandbox from the kit bedrock"
expect_equals "bedrock" "$(cat "${DATA}/kits/owner-ws")" "run.sh keeps the kit bedrock of the sandbox"
expect_equals "kit bedrock" "$(sed -n 2p "${KITS}/sandboxer-bedrock-c1/rootfs/etc/claude-code/sandboxer/version")" \
    "the version file names the kit"
[[ -f "${KITS}/sandboxer-bedrock-c1/rootfs/etc/claude-code/managed-settings.d/60-bedrock.json" ]] ||
    fail "the kit bedrock has the Bedrock settings"
[[ ! -e "${KITS}/sandboxer-personal-c1/rootfs/etc/claude-code/managed-settings.d/60-bedrock.json" ]] ||
    fail "the kit personal has no Bedrock settings"
expect_equals "${START_CALL}${CLAUDE_CALL};" "$(FAKE_SANDBOXES=owner-ws run claude)" \
    "run.sh with no kit starts the sandbox that exists with its kit"
expect_equals "${START_CALL}${CLAUDE_CALL};" "$(FAKE_SANDBOXES=owner-ws run --kit bedrock claude)" \
    "run.sh starts the sandbox that exists when the kit is the same"
expect_equals "exit 1;" "$(FAKE_SANDBOXES=owner-ws run --kit personal claude)" \
    "run.sh stops when the sandbox that exists has another kit"
expect_contains "$(cat "${WORK_DIR}/output")" "the sandbox owner-ws has the kit bedrock, not personal" \
    "run.sh names the kit of the sandbox"
expect_equals "${START_CALL}${CLAUDE_CALL};" "$(FAKE_SANDBOXES=other-ws DIR="${PROJECTS}" run --kit personal owner/ws claude | sed 's/^kit staged;sbx create[^;]*;//')" \
    "run.sh takes the kit, then the project folder"

for ARGS in "" "--help" "-h"; do
    expect_equals "" "$(run ${ARGS:+"${ARGS}"})" "run.sh ${ARGS:-with no arguments} starts nothing"
    expect_contains "$(cat "${WORK_DIR}/output")" "Usage: run.sh" "run.sh ${ARGS:-with no arguments} shows the usage"
done

report
