#!/usr/bin/env bash
# shellcheck disable=SC2016

set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/harness.sh"

MISE_SOURCE="${COMMON_SOURCE_DIR}/mise"
VERSIONS_SOURCE="${ROOTFS_SOURCE_DIR}/opt/mise/tool_versions.env"
DOCKERFILE="$(cat "${COMMON_SOURCE_DIR}/kit.dockerfile")"

[[ "${DOCKERFILE}" =~ FROM\ docker\.io/jdxcode/mise:[0-9]+\.[0-9]+\.[0-9]+-debian@sha256:[0-9a-f]{64}\ AS\ mise-tools ]] ||
    fail "the mise build stage starts from the Debian image of mise with a pinned version and digest"
expect_contains "${DOCKERFILE}" \
    "ENV MISE_DATA_DIR=/usr/local/share/mise MISE_CONFIG_DIR=/tmp/mise-config MISE_CACHE_DIR=/tmp/mise-cache" \
    "the mise build stage installs the tools in /usr/local/share/mise, not in /mise of the mise image"
expect_contains "${DOCKERFILE}" "RUN bash /tmp/mise/install_tools.sh /tmp/mise/tool_versions.env" \
    "the kit image installs the tools in a build stage"
for LINE in "COPY --from=mise-tools /usr/local/bin/ /usr/local/bin/" \
    "COPY --from=mise-tools /usr/local/share/mise/installs/ /usr/local/share/mise/installs/" \
    "COPY --from=mise-tools /etc/mise/ /etc/mise/"; do
    expect_contains "${DOCKERFILE}" "${LINE}" "the kit image has '${LINE}'"
done

VERSIONS="$(cat "${VERSIONS_SOURCE}")"
[[ "${VERSIONS}" =~ PYTHON_VERSION=3\.[0-9]+\.[0-9]+ ]] || fail "tool_versions.env pins Python 3: ${VERSIONS}"
[[ "${VERSIONS}" =~ UV_VERSION=[0-9]+\.[0-9]+\.[0-9]+ ]] || fail "tool_versions.env pins uv: ${VERSIONS}"
[[ "${VERSIONS}" =~ NODE_VERSION=22\.[0-9]+\.[0-9]+ ]] || fail "tool_versions.env pins Node 22: ${VERSIONS}"
[[ "${VERSIONS}" =~ SHELLCHECK_VERSION=[0-9]+\.[0-9]+\.[0-9]+ ]] || fail "tool_versions.env pins shellcheck: ${VERSIONS}"
# shellcheck source=kits/common/rootfs/opt/mise/tool_versions.env
source "${VERSIONS_SOURCE}"
for VERSION in "${PYTHON_VERSION}" "${UV_VERSION}" "${NODE_VERSION}" "${SHELLCHECK_VERSION}"; do
    expect_equals "kits/common/rootfs/opt/mise/tool_versions.env" \
        "$(cd "${REPO_DIR}" && grep -rlF "${VERSION}" kits README.md run.sh)" \
        "only tool_versions.env has the pinned version ${VERSION}"
done

fake_bin mise <<MISE
#!/usr/bin/env bash
echo "mise \$* \${MISE_DATA_DIR:-} \${MISE_YES:-}" >>"${WORK_DIR}/mise-calls"
case "\$1" in
    reshim) mkdir -p "\${MISE_DATA_DIR}/shims" "\${MISE_DATA_DIR}/installs/node" &&
        touch "\${MISE_DATA_DIR}/shims/node" "\${MISE_DATA_DIR}/shims/python" "\${MISE_DATA_DIR}/shims/mise" ;;
esac
MISE
mkdir -p "${WORK_DIR}/image/bin"
echo "mise binary" >"${WORK_DIR}/image/bin/mise"
BIN_DIR="${WORK_DIR}/image/bin" MISE_SYSTEM_CONFIG_DIR="${WORK_DIR}/image/etc/mise" \
    MISE_DATA_DIR="${WORK_DIR}/image/share/mise" bash "${MISE_SOURCE}/install_tools.sh" "${VERSIONS_SOURCE}" ||
    fail "install_tools.sh installs the tools"
expect_equals "mise install python@${PYTHON_VERSION} uv@${UV_VERSION} node@${NODE_VERSION} \
shellcheck@${SHELLCHECK_VERSION} ${WORK_DIR}/image/share/mise 1;mise reshim ${WORK_DIR}/image/share/mise 1;" \
    "$(tr '\n' ';' <"${WORK_DIR}/mise-calls")" \
    "install_tools.sh installs the pinned Python, uv, Node and shellcheck with mise, then makes the shims"
expect_equals "[tools]
python = \"${PYTHON_VERSION}\"
uv = \"${UV_VERSION}\"
node = \"${NODE_VERSION}\"
shellcheck = \"${SHELLCHECK_VERSION}\"" "$(cat "${WORK_DIR}/image/etc/mise/config.toml")" \
    "the system config of mise selects Python, uv, Node and shellcheck for each folder"
expect_equals "mise node->mise python->mise" \
    "$(cd "${WORK_DIR}/image/bin" && for FILE in *; do
        if [[ -L "${FILE}" ]]; then echo "${FILE}->$(readlink "${FILE}")"; else echo "${FILE}"; fi
    done | xargs)" "install_tools.sh links each shim to mise in PATH and keeps the mise binary"

report
