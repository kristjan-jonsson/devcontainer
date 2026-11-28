# Claude Code .NET sandbox (Podman on macOS)

A Mac/Podman take on Milan Jovanović's "Claude Code sandbox VPS" setup: .NET 11 SDK and Claude Code
in a non-root container. Outbound traffic is blocked except for an allowlist.

## One-time setup

```sh
npm install -g @devcontainers/cli          # or use `npx @devcontainers/cli`
podman machine stop
podman machine set --memory 8192 --cpus 6 --disk-size 40   # .NET builds need room
podman machine start
```

## Use it in a project

Copy `.devcontainer/` into the repo root, then:

```sh
alias dc='devcontainer --docker-path podman'

dc up   --workspace-folder .                            # build + start (+ firewall)
dc exec --workspace-folder . claude                     # first run: log in, then /exit
dc exec --workspace-folder . claude --permission-mode bypassPermissions
dc up   --workspace-folder . --remove-existing-container  # rebuild after changes
```

VS Code: set `"dev.containers.dockerPath": "podman"`, then run "Reopen in Container".

## What's in it

| File | Purpose |
|---|---|
| `Dockerfile` | `mcr.microsoft.com/dotnet/sdk:11.0` + Claude Code (native installer), user `claude` (uid 1000) |
| `devcontainer.json` | Podman run args, volumes for the Claude login and NuGet cache, read-only `.devcontainer` |
| `init-firewall.sh` | nftables default-deny firewall. Runs on every start, re-resolves hosts every 10s, and blocks all outbound traffic if setup fails |
| `allowed-domains.txt` | Hosts allowed through the firewall (GitHub is added from `api.github.com/meta`). Rebuild after editing |

## Podman-specific notes

- `--userns=keep-id:uid=1000,gid=1000` makes files Claude creates in `/workspace` show up as owned by you on the Mac.
- The firewall lives in the container's own network namespace. It does not touch the Podman VM or your Mac.
- The app port 5080 is not published. Use `forwardPorts` in VS Code, or add `-p 127.0.0.1:5080:5080` to `runArgs`.
- DNS to the container's resolver is allowed, which leaves a small exfiltration channel. This matches the original setup.
