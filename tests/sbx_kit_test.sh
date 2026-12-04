#!/usr/bin/env bash
# shellcheck disable=SC2016

set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/harness.sh"

DOCKERFILE="$(<"${COMMON_SOURCE_DIR}/kit.dockerfile")"
CLAUDE_HOSTS="api.anthropic.com platform.claude.com downloads.claude.ai claude.com mcp-proxy.anthropic.com \
bridge.claudeusercontent.com"
BEDROCK_HOSTS="bedrock-runtime.us-east-1.amazonaws.com bedrock.us-east-1.amazonaws.com"
COMMON_HOSTS="github.com api.github.com codeload.github.com *.githubusercontent.com registry.npmjs.org pypi.org \
files.pythonhosted.org api.telegram.org localhost 127.0.0.1 192.168.0.0/16"

file_list() {
    (cd "$1" && find -L . -type f ! -name .DS_Store ! -path '*/__pycache__/*' | sort)
}

expect_equals "bedrock common personal stage.sh" "$(cd "${KITS_SOURCE_DIR}" && echo *)" \
    "kits/ has the common part, two kits and stage.sh"
expect_equals "exit 2" "$(bash "${STAGE_SCRIPT}" "${WORK_DIR}/no-kit" c1 2>/dev/null || echo "exit $?")" \
    "stage.sh needs the commit and the kit name"
for NAME in common unknown; do
    expect_equals "exit 1" "$(bash "${STAGE_SCRIPT}" "${WORK_DIR}/${NAME}" c1 "${NAME}" 2>/dev/null || echo "exit $?")" \
        "stage.sh refuses the kit name ${NAME}"
done

for KIT_NAME in "${KIT_NAMES[@]}"; do
    KIT_DIR="${WORK_DIR}/kit-${KIT_NAME}"
    KIT_SOURCE_DIR="${KITS_SOURCE_DIR}/${KIT_NAME}"
    MANAGED_DIR="${KIT_DIR}/rootfs/etc/claude-code"
    bash "${STAGE_SCRIPT}" "${KIT_DIR}" c1 "${KIT_NAME}" || fail "stage.sh stages the kit ${KIT_NAME}"
    expect_equals "exit 1" "$(bash "${STAGE_SCRIPT}" "${KIT_DIR}" c1 "${KIT_NAME}" 2>/dev/null || echo "exit $?")" \
        "stage.sh refuses a folder that exists"
    expect_equals $'commit c1\nkit '"${KIT_NAME}" "$(cat "${MANAGED_DIR}/sandboxer/version")" \
        "the version file of the kit ${KIT_NAME} has the commit and the kit name"
    expect_equals "$( (file_list "${COMMON_SOURCE_DIR}"; file_list "${KIT_SOURCE_DIR}") | sort -u | xargs)" \
        "$(file_list "${KIT_DIR}" | grep -vx ./rootfs/etc/claude-code/sandboxer/version | xargs)" \
        "the kit context of ${KIT_NAME} is kits/common with kits/${KIT_NAME} on it, and the version file"
    cmp -s "${KIT_SOURCE_DIR}/kit.yaml" "${KIT_DIR}/kit.yaml" || fail "the kit context has kits/${KIT_NAME}/kit.yaml"
    expect_equals "" "$(find "${KIT_DIR}" -perm -o+w ! -type l)" "the kit ${KIT_NAME} has no files that all users can write"
    expect_equals "" "$(find "${KIT_DIR}" ! -perm -o+r ! -type l)" "the kit ${KIT_NAME} has no files that the agent cannot read"

    DESCRIPTOR="${KIT_SOURCE_DIR}/kit.yaml"
    DESCRIPTOR_TEXT="$(<"${DESCRIPTOR}")"
    expect_contains "${DESCRIPTOR_TEXT}" "kind: workload" "the kit ${KIT_NAME} is a workload"
    expect_contains "${DESCRIPTOR_TEXT}" "displayName: sandboxer-${KIT_NAME}" "the kit ${KIT_NAME} has its name"
    expect_contains "${DESCRIPTOR_TEXT}" "- type: com.docker.sandbox/sbx@1" "the kit ${KIT_NAME} is an agent sandbox of sbx"
    expect_equals "github.com api.github.com codeload.github.com" "$(policy_hosts install "${DESCRIPTOR}")" \
        "the install network policy of ${KIT_NAME} has only the GitHub hosts of the plugin marketplaces"
    for LINE in "name: GH_TOKEN" "{domain: api.github.com, header: Authorization, format: \"Bearer %s\"}" \
        "{domain: github.com, scheme: basic, username: x-access-token}"; do
        expect_contains "${DESCRIPTOR_TEXT}" "${LINE}" "the credential entries of ${KIT_NAME} have '${LINE}'"
    done
    HOOKS="$(sed -n '/^      install:$/,$p' "${DESCRIPTOR}")"
    CLAUDE_JSON_LINE="$(grep -n 'write_claude_json.sh /opt/sandboxer/claude.json /home/agent/.claude.json' <<<"${HOOKS}" |
        cut -d: -f1)"
    PLUGIN_LINE="$(grep -n 'claude plugin list' <<<"${HOOKS}" | head -1 | cut -d: -f1)"
    [[ -n "${CLAUDE_JSON_LINE}" && -n "${PLUGIN_LINE}" && "${CLAUDE_JSON_LINE}" -lt "${PLUGIN_LINE}" ]] ||
        fail "the install hook 'claude plugin list' of ${KIT_NAME} runs after the hook that writes ~/.claude.json"
    expect_lacks "${HOOKS}" "settings.json" "no install hook of ${KIT_NAME} writes ~/.claude/settings.json"
done

PERSONAL="${KITS_SOURCE_DIR}/personal/kit.yaml"
BEDROCK="${KITS_SOURCE_DIR}/bedrock/kit.yaml"
expect_equals "${CLAUDE_HOSTS} ${COMMON_HOSTS}" "$(policy_hosts runtime "${PERSONAL}")" \
    "the kit personal reaches the Claude hosts and the common hosts, not Bedrock"
expect_equals "${BEDROCK_HOSTS} ${COMMON_HOSTS}" "$(policy_hosts runtime "${BEDROCK}")" \
    "the kit bedrock reaches Bedrock and the common hosts, not the Claude hosts"
expect_equals "anthropic github" "$(sed -n 's/^ *service: *//p' "${PERSONAL}" | xargs)" \
    "the kit personal has the credentials of claude.ai and GitHub"
expect_equals "bedrock github" "$(sed -n 's/^ *service: *//p' "${BEDROCK}" | xargs)" \
    "the kit bedrock has the credentials of Bedrock and GitHub"
expect_contains "$(<"${PERSONAL}")" "tokenEndpoint: {host: platform.claude.com, path: /v1/oauth/token}" \
    "the kit personal gives the Anthropic access through claude.ai OAuth"
for HOST in ${BEDROCK_HOSTS}; do
    expect_contains "$(<"${BEDROCK}")" "{domain: ${HOST}, header: Authorization, format: \"Bearer %s\"}" \
        "the proxy puts the Bedrock key in the requests to ${HOST}"
done
expect_lacks "$(<"${BEDROCK}")" "oauth:" "the kit bedrock has no claude.ai OAuth"
for LINE in ANTHROPIC_API_KEY apiKeyHelper amazonaws; do
    expect_lacks "$(<"${PERSONAL}")" "${LINE}" "the kit personal has no other account"
done
expect_equals "1 2" "$(grep -c 'proxyManaged: true' "${PERSONAL}") $(grep -c 'proxyManaged: true' "${BEDROCK}")" \
    "the credential entries give placeholders for GH_TOKEN and AWS_BEARER_TOKEN_BEDROCK"
BEDROCK_SETTINGS="${KITS_SOURCE_DIR}/bedrock/rootfs/etc/claude-code/managed-settings.d/60-bedrock.json"
expect_equals "1 us-east-1 1 1" \
    "$(jq -r '.env | "\(.CLAUDE_CODE_USE_BEDROCK) \(.AWS_REGION) \(.CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC) \(.DISABLE_AUTOUPDATER)"' \
        "${BEDROCK_SETTINGS}")" \
    "the kit bedrock makes Claude Code use Bedrock and send no traffic to the Claude hosts"
expect_contains "${BEDROCK_HOSTS}" "$(jq -r '.env.AWS_REGION' "${BEDROCK_SETTINGS}")" \
    "the Bedrock hosts of the policy are in the region of the settings"

expect_equals "" "$(grep -rl '/etc/claude-code/sandboxer/skills' "${SKILLS_SOURCE_DIR}" || true)" \
    "the skills find their scripts with \${CLAUDE_SKILL_DIR}, not with a fixed path"
expect_equals "false" "$(git config -f "${ROOTFS_SOURCE_DIR}/etc/gitconfig" commit.gpgsign)" \
    "the system git config does not sign the commits"
expect_equals "agent" "$(jq -r '.group' "${ROOTFS_SOURCE_DIR}/etc/docker/daemon.json")" \
    "the Docker Engine of the VM gives its socket to the group agent, so the agent runs docker with no sudo"

SETTINGS="${SETTINGS_SOURCE}"
jq -e . "${SETTINGS}" >/dev/null || fail "the managed settings are valid JSON"
expect_equals "" "$(jq -r '.extraKnownMarketplaces | to_entries[] | select(.value.source.source != "github") | .key' \
    "${SETTINGS}")" "the managed settings get each marketplace from GitHub"
cat >"${WORK_DIR}/plugin-settings.json" <<'JSON'
{
  "enabledPlugins": {"one@market": true, "off@market": false, "local@builtin": true, "two@other": true},
  "extraKnownMarketplaces": {
    "market": {"source": {"source": "github", "repo": "owner/market"}},
    "other": {"source": {"source": "github", "repo": "owner/other"}}
  }
}
JSON
bash "${COMMON_SOURCE_DIR}/plugins/plugin_list.sh" "${WORK_DIR}/plugin-settings.json" >"${WORK_DIR}/plugins.txt" ||
    fail "plugin_list.sh runs"
expect_equals "owner/market one@market;owner/other two@other;" "$(tr '\n' ';' <"${WORK_DIR}/plugins.txt")" \
    "plugin_list.sh names the marketplace repo of each enabled plugin that is not built in"
fake_bin claude <<CLAUDE
#!/usr/bin/env bash
echo "claude \$*" >>"${WORK_DIR}/plugin-calls"
CLAUDE
bash "${COMMON_SOURCE_DIR}/plugins/install_plugins.sh" "${WORK_DIR}/plugins.txt" user || fail "install_plugins.sh runs"
expect_equals "claude plugin marketplace add owner/market;claude plugin install one@market --scope user -y;\
claude plugin marketplace add owner/other;claude plugin install two@other --scope user -y;" \
    "$(tr '\n' ';' <"${WORK_DIR}/plugin-calls")" "install_plugins.sh adds the marketplace and installs each plugin of the list"
expect_lacks "$(bash "${COMMON_SOURCE_DIR}/plugins/plugin_list.sh" "${SETTINGS}")" "null " \
    "each enabled plugin of the managed settings has its marketplace in extraKnownMarketplaces"
expect_equals "bypassPermissions true true" \
    "$(jq -r '"\(.permissions.defaultMode) \(.skipDangerousModePermissionPrompt) \(.alwaysThinkingEnabled)"' "${SETTINGS}")" \
    "the managed settings start in bypass mode with no warning and with thinking"
expect_equals "Notification Stop StopFailure UserPromptSubmit" \
    "$(jq -r '[.hooks | to_entries[] | select(.value[0].hooks[0].command == "/usr/local/bin/sbx-claude-hook claude")
        | .key] | sort | join(" ")' "${SETTINGS}")" \
    "the managed settings send the session state to sbx with sbx-claude-hook"

expect_equals "mcp-gateway" "$(jq -r '.mcpServers | keys_unsorted | join(" ")' "${CLAUDE_JSON_SOURCE}")" \
    "the ~/.claude.json template has only the MCP gateway of sbx: the gateway serves the remote MCP servers"
expect_equals '{"type":"http","url":"${MCP_GATEWAY_URL}","headers":{"Authorization":"Bearer ${MCP_SENTINEL_TOKEN_NAME}"}}' \
    "$(jq -c '.mcpServers["mcp-gateway"]' "${CLAUDE_JSON_SOURCE}")" \
    "the MCP gateway of sbx is a server of the ~/.claude.json template with the URL and the sentinel token of the sbx environment"
WRITE_CLAUDE_JSON="${ROOTFS_SOURCE_DIR}/opt/sandboxer/write_claude_json.sh"
WORKSPACE_DIR=/Users/me/project bash "${WRITE_CLAUDE_JSON}" "${CLAUDE_JSON_SOURCE}" "${WORK_DIR}/claude.json" ||
    fail "write_claude_json.sh runs"
expect_equals "true true" \
    "$(jq -r '[.projects["/"], .projects["/Users/me/project"]] | map(.hasTrustDialogAccepted) | join(" ")' \
        "${WORK_DIR}/claude.json")" "write_claude_json.sh trusts / and the project folder"
expect_equals "$(jq -c 'del(.projects)' "${CLAUDE_JSON_SOURCE}")" "$(jq -c 'del(.projects)' "${WORK_DIR}/claude.json")" \
    "write_claude_json.sh keeps the other keys of the template"
env -u WORKSPACE_DIR bash "${WRITE_CLAUDE_JSON}" "${CLAUDE_JSON_SOURCE}" "${WORK_DIR}/claude-no-workspace.json" ||
    fail "write_claude_json.sh runs with no WORKSPACE_DIR"
expect_equals '["/"]' "$(jq -c '.projects | keys' "${WORK_DIR}/claude-no-workspace.json")" \
    "write_claude_json.sh trusts only / when sbx gives no WORKSPACE_DIR"
expect_equals "true true true true" \
    "$(jq -r '[.hasCompletedOnboarding, .hasSeenAutoDefaultNudge, .bypassPermissionsModeAccepted,
        .projects["/"].hasTrustDialogAccepted] | map(tostring) | join(" ")' "${CLAUDE_JSON_SOURCE}")" \
    "the ~/.claude.json template skips the onboarding, the auto mode nudge and the bypass warning"

expect_equals "block: mise;block: plugins;block: rootfs;" \
    "$(sed -n 's/^# ---- \(block: .*\) ----$/\1/p' <<<"${DOCKERFILE}" | tr '\n' ';')" \
    "the final stage has one block for each tool set, with the files of rootfs/ last"
expect_equals "" "$(sed -n '/^FROM docker.io\/sbx\/claude$/,$p' <<<"${DOCKERFILE}" | grep '^RUN ' || true)" \
    "the final stage runs no command: the build stages make the files"
expect_equals "docker.io/sbx/claude" "$(grep '^FROM ' <<<"${DOCKERFILE}" | tail -1 | cut -d' ' -f2)" \
    "the final stage extends the claude image of sbx"
expect_equals "COPY rootfs/ /" "$(sed -n '/^# ---- block: rootfs ----$/,$p' <<<"${DOCKERFILE}" |
    grep -E '^(COPY|RUN|ADD)')" "the rootfs block only copies rootfs/ of the kit"
expect_equals "" "$(grep '^FROM ' <<<"${DOCKERFILE}" | grep -vE '^FROM (mise-tools|docker\.io/sbx/claude)( |$)' |
    grep -vE '^FROM docker\.io/[^ @]+:[^ @]+@sha256:[0-9a-f]{64} AS ' || true)" \
    "each image from a registry, except the claude image of sbx, has a version and a digest"
for LINE in \
    "ENV CLAUDE_CODE_PLUGIN_SEED_DIR=/opt/sandboxer/seed" \
    "COPY plugins/plugin_list.sh rootfs/etc/claude-code/managed-settings.d/50-sandboxer.json /tmp/" \
    "COPY --from=plugin-list /tmp/plugins.txt /tmp/" "USER agent" \
    "ENTRYPOINT [\"claude\", \"--dangerously-skip-permissions\"]"; do
    expect_contains "${DOCKERFILE}" "${LINE}" "the image has '${LINE}'"
done

report
