# shellcheck shell=bash disable=SC2034

if ! command -v jq >/dev/null 2>&1; then
  echo "jq is required to run these tests." >&2
  exit 1
fi

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
KITS_SOURCE_DIR="${REPO_DIR}/kits"
COMMON_SOURCE_DIR="${KITS_SOURCE_DIR}/common"
KIT_NAMES=(personal bedrock)
STAGE_SCRIPT="${KITS_SOURCE_DIR}/stage.sh"
ROOTFS_SOURCE_DIR="${COMMON_SOURCE_DIR}/rootfs"
MANAGED_SOURCE_DIR="${ROOTFS_SOURCE_DIR}/etc/claude-code"
SKILLS_SOURCE_DIR="${MANAGED_SOURCE_DIR}/.claude/skills"
RULES_SOURCE_DIR="${MANAGED_SOURCE_DIR}/.claude/rules"
SETTINGS_SOURCE="${MANAGED_SOURCE_DIR}/managed-settings.d/50-sandboxer.json"
CLAUDE_JSON_SOURCE="${ROOTFS_SOURCE_DIR}/opt/sandboxer/claude.json"
WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/harness.XXXXXX")"
trap 'rm -rf "${WORK_DIR}"' EXIT
mkdir -p "${WORK_DIR}/bin"
export PATH="${WORK_DIR}/bin:${PATH}"

FAILURES=0

fail() {
  echo "  FAIL: $1" >&2
  FAILURES=$((FAILURES + 1))
}

expect_equals() {
  local EXPECTED="$1"
  local ACTUAL="$2"
  local WHAT="$3"
  [[ "${ACTUAL}" == "${EXPECTED}" ]] || fail "${WHAT}: expected '${EXPECTED}', got '${ACTUAL}'"
}

expect_contains() {
  local HAYSTACK="$1"
  local NEEDLE="$2"
  local WHAT="$3"
  [[ "${HAYSTACK}" == *"${NEEDLE}"* ]] || fail "${WHAT}: '${NEEDLE}' is missing from '${HAYSTACK}'"
}

expect_lacks() {
  local HAYSTACK="$1"
  local NEEDLE="$2"
  local WHAT="$3"
  [[ "${HAYSTACK}" != *"${NEEDLE}"* ]] || fail "${WHAT}: '${NEEDLE}' is present in '${HAYSTACK}'"
}

policy_hosts() {
  local PHASE="$1" DESCRIPTOR="$2" END='^ *- type:'
  [[ "${PHASE}" != install ]] || END='^ *runtime:$'
  sed -n "/^ *${PHASE}:\$/,/${END}/s/^ *- \"*\([^\": ]*\)\"*\$/\1/p" "${DESCRIPTOR}" | xargs
}

fake_bin() {
  cat >"${WORK_DIR}/bin/$1"
  chmod +x "${WORK_DIR}/bin/$1"
}

report() {
  if [[ "${FAILURES}" -gt 0 ]]; then
    echo "${FAILURES} assertion(s) failed." >&2
    exit 1
  fi
  echo "All tests passed."
}
