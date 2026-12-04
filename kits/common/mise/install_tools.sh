#!/usr/bin/env bash

set -euo pipefail

if [[ $# -ne 1 ]]; then
    echo "Usage: $(basename "$0") <tool_versions.env>" >&2
    exit 2
fi

VERSIONS_FILE="$1"
BIN_DIR="${BIN_DIR:-/usr/local/bin}"
MISE_SYSTEM_CONFIG_DIR="${MISE_SYSTEM_CONFIG_DIR:-/etc/mise}"
# shellcheck source=kits/common/rootfs/opt/mise/tool_versions.env
source "${VERSIONS_FILE}"
export MISE_DATA_DIR="${MISE_DATA_DIR:-/usr/local/share/mise}"
export MISE_CACHE_DIR="${MISE_CACHE_DIR:-/tmp/mise-cache}" MISE_STATE_DIR="${MISE_STATE_DIR:-/tmp/mise-state}"
export MISE_CONFIG_DIR="${MISE_CONFIG_DIR:-/tmp/mise-config}" MISE_YES=1

mkdir -p "${MISE_SYSTEM_CONFIG_DIR}" "${BIN_DIR}"
cat >"${MISE_SYSTEM_CONFIG_DIR}/config.toml" <<TOML
[tools]
python = "${PYTHON_VERSION}"
uv = "${UV_VERSION}"
node = "${NODE_VERSION}"
shellcheck = "${SHELLCHECK_VERSION}"
TOML
mise install "python@${PYTHON_VERSION}" "uv@${UV_VERSION}" "node@${NODE_VERSION}" "shellcheck@${SHELLCHECK_VERSION}"
mise reshim
for SHIM in "${MISE_DATA_DIR}/shims/"*; do
    [[ -e "${BIN_DIR}/${SHIM##*/}" ]] || ln -s mise "${BIN_DIR}/${SHIM##*/}"
done
chmod -R go+rX,go-w "${MISE_DATA_DIR}/installs" "${MISE_SYSTEM_CONFIG_DIR}"
