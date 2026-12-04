#!/usr/bin/env bash

set -euo pipefail

if [[ $# -ne 3 ]]; then
    echo "Usage: $(basename "$0") <new kit folder> <commit of the config> <kit name>" >&2
    exit 2
fi

KITS_SOURCE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/kits" && pwd -P)"
KIT_DIR="$1"
COMMIT="$2"
KIT_NAME="$3"

if [[ "${KIT_NAME}" == common || ! -f "${KITS_SOURCE_DIR}/${KIT_NAME}/kit.yaml" ]]; then
    echo "Error: ${KIT_NAME} is not a kit. The kits are the folders of kits/ with a kit.yaml." >&2
    exit 1
fi
if [[ -e "${KIT_DIR}" ]]; then
    echo "Error: ${KIT_DIR} exists. Give a new folder." >&2
    exit 1
fi

umask 022
mkdir -p "${KIT_DIR}"
for SOURCE in common "${KIT_NAME}"; do
    (cd "${KITS_SOURCE_DIR}/${SOURCE}" && COPYFILE_DISABLE=1 tar -cf - .) | tar -xf - -C "${KIT_DIR}"
done
printf 'commit %s\nkit %s\n' "${COMMIT}" "${KIT_NAME}" >"${KIT_DIR}/rootfs/etc/claude-code/sandboxer/version"

find "${KIT_DIR}" \( -name __pycache__ -o -name .DS_Store \) -prune -exec rm -rf {} +
chmod -R u+w,go+rX,go-w "${KIT_DIR}"
