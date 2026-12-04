# sandboxer

Run Claude Code agents in [Docker Sandboxes](https://docs.docker.com/ai/sandboxes/) (`sbx`): one sandbox for each
project, the agent config as code, the secrets behind the proxy, and one kit for each account.

This repo is a demo of the setup of the article "Agents at hand: my Claude Code setup for Docker Sandboxes". It is a
small version of the config that I use each day: one skill, two rules, the docs of one development flow and a small
set of tools. Copy it and change it for your work.

## Ideas

| Idea | Where it is |
| --- | --- |
| No permission prompts. The sandbox limits what the agent can do, not each step. | `run.sh` starts `claude --dangerously-skip-permissions`. The managed settings have `bypassPermissions` and a short `deny` list that stops a mistake: a force push, a read of `.env`. |
| The VM is the boundary. | Each sandbox is a microVM with its own Docker Engine. Two projects can both start PostgreSQL on port 5432. |
| The host sees each change. | The sandbox mounts only the project folder of the host, at the same path. You review the changes in your IDE. |
| The config is code, out of the reach of the agent. | `run.sh` stages the kit from its own clone (`~/Sandboxer`), at the commit of that clone. The agent cannot change the config of its next sandbox. |
| The agent sees no secret. | `credential@1` entries of `kit.yaml`: in the sandbox the variables hold placeholders, and the sbx proxy puts the real value in the requests. |
| The network is an allow list. | The `network-policy@1` entry of `kit.yaml` is the only list of hosts that the sandbox reaches. |
| One kit for each account. | `kits/personal` uses a claude.ai account and cannot reach Bedrock. `kits/bedrock` uses AWS Bedrock and cannot reach the Claude hosts. |

## Requirements

On the host: `sbx`, `docker` with `buildx` and `git`.

## Install

Clone the repo one time, outside your project folders. `run.sh` refuses an install clone that is in the project
folder or contains it.

```bash
git clone https://github.com/crionuke/sandboxer.git ~/Sandboxer
```

## Keys

No key is in the kit image or in the project. Set the keys from a plain terminal of the host, not from a Claude Code
session.

| Key | Kit | Command on the host | Host of the requests |
| --- | --- | --- | --- |
| claude.ai login | `personal` | Log in to Claude in the first session of the sandbox | `api.anthropic.com` |
| Bedrock API key (`AWS_BEARER_TOKEN_BEDROCK`) | `bedrock` | `sbx secret set bedrock` | `bedrock-runtime.us-east-1.amazonaws.com` |
| GitHub token (`GH_TOKEN`) | all | `sbx secret set github` | `api.github.com`, `github.com` |
| `ADMIN_TG_BOT_TOKEN`, `ADMIN_TG_CHAT_ID` | all | `export` in the shell profile of the host | `api.telegram.org` |
| `mcp:context7:api-key` | all | `sbx secret set mcp:context7:api-key` | The MCP gateway of sbx |
| `MCP_GATEWAY_URL`, `MCP_SENTINEL_TOKEN_NAME` | all | None: sbx sets them in each sandbox | The MCP gateway of sbx |

- The Telegram keys of the `notify-admin` skill are not sbx secrets: the Bot API has the token in the URL path, and
  the proxy puts a key only in a header. On each run, `run.sh` gives them to Claude or Bash with `sbx exec -e`.
- `run.sh claude` registers the MCP server `context7` in the MCP gateway of sbx when `sbx mcp ls` does not list it.
  The agent adds a server of the gateway to its session with `mcp-add`.
- The kit `bedrock` uses the region `us-east-1`. To use another region, change the Bedrock hosts in
  `kits/bedrock/kit.yaml` and `AWS_REGION` in `kits/bedrock/rootfs/etc/claude-code/managed-settings.d/60-bedrock.json`.

## Run

```bash
~/Sandboxer/run.sh [--kit personal|bedrock] [project folder] claude [claude arguments]
~/Sandboxer/run.sh [--kit personal|bedrock] [project folder] bash [bash arguments]
```

For example:

```bash
~/Sandboxer/run.sh ~/Workspace/<owner>/<repo> claude
~/Sandboxer/run.sh --kit bedrock ~/Workspace/<work-owner>/<repo> claude
```

- The project folder is a folder in the home folder. The default is the current folder.
- The sandbox name is `<owner>-<repo>`: the last two folders of the path of the project folder.
- When the sandbox does not exist, `run.sh` stages the kit and makes the sandbox with `sbx create`. The default kit is
  `personal`. The first build of the image takes several minutes.
- A sandbox keeps its kit. `run.sh` with no `--kit` uses it, and `run.sh` stops when `--kit` names another kit. To
  change the kit, remove the sandbox.
- Then `run.sh` starts the sandbox and opens Claude or a Bash login shell in it with `sbx exec`. Each run of
  `run.sh claude` opens one more session in the same sandbox.
- The sandbox mounts the project folder at the same path, and `~/.local/share/sandboxer/projects/<owner>-<repo>` of
  the host at `/home/agent/.claude/projects`. The memory files and the session logs stay when you remove the sandbox.
- To get a new image or config: stop the sessions, push the clones that are only in the VM, remove the sandbox with
  `sbx rm --force <owner>-<repo>`, then run `run.sh` again.

## Layout

| Path | Contents |
| --- | --- |
| `run.sh` | Stages the kit, registers the MCP servers, makes or starts the sandbox and opens Claude or Bash in it. |
| `kits/stage.sh` | Stages the kit context: `kits/common` with `kits/<kit>` on it, and the version file. |
| `kits/common/kit.dockerfile` | The image: it extends `docker.io/sbx/claude`, with one block for each tool set. |
| `kits/common/rootfs/` | The files of the image at their paths in the sandbox: `kits/common/rootfs/<path>` is `/<path>`. |
| `kits/common/rootfs/etc/claude-code/` | The managed config of Claude Code: `CLAUDE.md`, the managed settings, the skill `notify-admin`, the rules and the docs of the development flow. |
| `kits/common/rootfs/opt/sandboxer/claude.json` | The template of `~/.claude.json`, with the MCP gateway of sbx. |
| `kits/common/mise/`, `kits/common/plugins/` | The scripts that run only at build time: the mise tools and the plugin seed. |
| `kits/personal/kit.yaml`, `kits/bedrock/kit.yaml` | The kit descriptors: the credentials, the network policy and the install hooks of each account. |
| `kits/bedrock/rootfs/` | The files that only the kit `bedrock` adds: the Bedrock settings of Claude Code. |
| `tests/` | The tests. |

The image has Claude Code, Python 3, uv, Node 22 and shellcheck from mise, and the plugin `mattpocock-skills`. To add
a tool set, add a block to `kit.dockerfile` before the `rootfs` block. To add an account, add a folder to `kits/` with
a `kit.yaml`.

## Pitfalls

- The proxy puts a key only in a header. A key in a URL path, such as the Telegram bot token, goes into the session
  as an environment variable.
- Updates are slow. A sandbox that exists does not get a new config: remove it and make it again. The files that are
  only in the VM are then deleted.
- The sandbox has no GPU and no display of the host. For these steps, the agent gives you the commands to run on the
  host.

## Checks

```bash
bash tests/run_all.sh
```

CI runs the same script on Linux.

## License

MIT
