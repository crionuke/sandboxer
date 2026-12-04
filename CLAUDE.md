# sandboxer

This repo is a demo config for Claude Code agents in Docker Sandboxes (`sbx`). `run.sh` stages a kit of `kits/` and
starts a sandbox from it. `kits/common/rootfs/` has the files of the image at their paths in the sandbox:
`kits/common/rootfs/<path>` is `/<path>`. `kits/<kit>/` adds the `kit.yaml` and the files of one account to the common
part. `kits/common/rootfs/etc/claude-code/CLAUDE.md` is the global instruction file of the sandboxes. It is not the
instruction file for this repo.

## Checks

```bash
bash tests/run_all.sh
```
