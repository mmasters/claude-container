# claude-devcontainer

Run Claude Code in Anthropic's official secure devcontainer — from the terminal, no VS Code required.

Each project gets its own isolated container with a locked-down egress firewall. Containers shut down automatically when you exit Claude. GitHub access works across all instances via SSH agent forwarding.

## Prerequisites

- **Docker Desktop** — installed and running
- **Node.js** — v18+ (for the devcontainer CLI)
- **Git**
- **python3**
- **SSH key added to GitHub** — [docs](https://docs.github.com/en/authentication/connecting-to-github-with-ssh)

## Install

```bash
# 1. Install the devcontainer CLI
npm install -g @devcontainers/cli

# 2. Run setup (clones Anthropic's devcontainer, patches firewall)
chmod +x setup.sh
./setup.sh

# 3. Add to your shell config
echo 'source ~/.claude-devcontainer/claude-dev.sh' >> ~/.zshrc
source ~/.zshrc
```

The first `claude-dev` invocation builds the Docker image (~2-3 min).
Subsequent runs start in seconds. You'll need to authenticate Claude
Code once per instance.

## Usage

```bash
# Start Claude Code in a project
claude-dev ~/projects/my-app

# Specify a port (default: 3000)
claude-dev ~/projects/my-api -p 3001

# Use current directory
claude-dev
claude-dev -p 5173

# Shell into a container (no Claude, for debugging)
claude-dev-shell ~/projects/my-app

# List all instances
claude-dev-ls

# Stop all instances
claude-dev-down

# Stop a specific instance
claude-dev-down my-app

# Remove an instance (stop + delete config)
claude-dev-rm my-app

# Rebuild (after editing template config)
claude-dev-rebuild

# Nuclear reset (kills all containers, clears volumes, start over)
claude-dev-nuke
```

When you exit Claude (via `/exit` or Ctrl+C), the container
automatically shuts down and frees the port.

## GitHub access

All instances share your host's GitHub credentials via **SSH agent
forwarding**. Your SSH keys never enter the container — they stay on
your host machine, and the container talks to them through a socket.

**Prerequisites:**

1. You have an SSH key added to GitHub ([guide](https://docs.github.com/en/authentication/connecting-to-github-with-ssh/adding-a-new-ssh-key-to-your-github-account))
2. Your SSH agent is running with the key loaded

```bash
# Verify on your host
ssh-add -l        # Should show your key
ssh -T git@github.com  # Should say "Hi <user>!"
```

Inside the container, `git push`, `git pull`, `git clone` over SSH
all work automatically. Your `~/.gitconfig` is also mounted read-only
so git knows your name and email.

**Note:** If you use HTTPS remotes instead of SSH, you'll need to
switch them:

```bash
git remote set-url origin git@github.com:user/repo.git
```

## Dev server access

Your app runs inside the container. Access it from your host browser:

```bash
claude-dev ~/projects/my-app              # → localhost:3000
claude-dev ~/projects/my-api -p 3001      # → localhost:3001
```

The firewall allows inbound connections on ports 3000–9000.
Egress remains locked down.

## Screenshots

`~/Desktop/Screenshots` is mounted read-only at the same host path.
Drag a screenshot into iTerm2 and the file path resolves inside the
container — no extra steps.

If macOS saves screenshots elsewhere (check System Settings →
Screenshots), edit the `screenshots_mount` line in
`~/.claude-devcontainer/claude-dev.sh` and run `claude-dev-rebuild`.

## Security

This wraps Anthropic's official devcontainer, which includes:

- **Default-deny egress firewall** — only npm, GitHub, and Anthropic API are reachable
- **Non-root execution** — runs as `node` user
- **Restricted sudo** — only the firewall script can run as root
- **Container isolation** — each project is sandboxed from your host
- **No host credential exposure** — `~/.claude` is never mounted; auth lives in isolated Docker volumes
- **SSH agent forwarding** — SSH keys stay on host, only the agent socket is shared

> **Note:** Anthropic recommends only using `--dangerously-skip-permissions`
> with trusted repositories. The container prevents host damage but
> cannot prevent exfiltration to whitelisted domains.

## Customizing the firewall

To allow additional domains (PyPI, a private registry, etc.):

```bash
nano ~/.claude-devcontainer/template/.devcontainer/init-firewall.sh
# Add domains to the allowlist
claude-dev-rebuild
```

## How it works

```
~/.claude-devcontainer/
├── claude-dev.sh                          # Shell functions
├── template/.devcontainer/
│   ├── devcontainer.json                  # Base config
│   ├── Dockerfile                         # From Anthropic
│   └── init-firewall.sh                   # From Anthropic (patched)
└── instances/
    ├── my-app/.devcontainer/              # Self-contained copy
    │   ├── devcontainer.json              # Generated (port, mounts, env)
    │   ├── Dockerfile                     # Copied from template
    │   └── init-firewall.sh              # Copied from template
    └── my-api/.devcontainer/
        └── ...
```

`setup.sh` clones Anthropic's reference devcontainer into `template/`.
Each `claude-dev` invocation creates a per-project instance with a full
copy of the build files and a generated `devcontainer.json`. No
symlinks, no relative paths — each instance is fully self-contained.

## Troubleshooting

**"template not found" error**: Run `setup.sh` again.

**Container won't start**: Make sure Docker Desktop is running.
Try `claude-dev-rm <instance>` and re-run `claude-dev`.

**"port is already allocated"**: Another container is using that port.
Either `claude-dev-down` to stop everything, or use `-p 3001`.

**DNS / network unreachable / can't connect to Anthropic**: The firewall
is in a bad state. Run `claude-dev-nuke` then `claude-dev` for a
completely fresh start.

**Git push/pull fails**: Check `ssh-add -l` on your host. If no keys
are listed, run `ssh-add` to load your key. macOS users may need
`ssh-add --apple-use-keychain`.

**Need to update Claude Code version**: Run `claude-dev-rebuild`.
The template pulls `@latest` by default.
