# ── Claude Code in devcontainer (multi-project) ─────────────────────────
# Source this file from your ~/.zshrc (or ~/.bashrc):
#   source ~/.claude-devcontainer/claude-dev.sh

_CLAUDE_DEV_DIR="$HOME/.claude-devcontainer"

# ── Stop a container by instance directory ───────────────────────────────
_claude_dev_stop() {
    local instance_dir="$1"
    local container_id
    container_id=$(docker ps -q --filter "label=devcontainer.local_folder=$instance_dir" 2>/dev/null)
    if [ -n "$container_id" ]; then
        docker stop "$container_id" >/dev/null 2>&1
        docker rm "$container_id" >/dev/null 2>&1
    fi
}

# ── Create or update a per-project instance ──────────────────────────────
# Each instance gets a full copy of all build files — no symlinks.
_claude_dev_ensure_instance() {
    local slug="$1"
    local port="$2"
    local project_dir="$3"

    local instance_dir="$_CLAUDE_DEV_DIR/instances/$slug/.devcontainer"
    local template_dir="$_CLAUDE_DEV_DIR/template/.devcontainer"

    mkdir -p "$instance_dir"

    # Copy build files from template into instance
    cp -f "$template_dir/Dockerfile" "$instance_dir/Dockerfile"
    cp -f "$template_dir/init-firewall.sh" "$instance_dir/init-firewall.sh"

    # Generate devcontainer.json with instance-specific settings
    python3 -c "
import json, os

with open('$template_dir/devcontainer.json', 'r') as f:
    config = json.load(f)

home = os.environ['HOME']
config['build'] = config.get('build', {})
config['build']['context'] = '.'
config['build']['dockerfile'] = 'Dockerfile'

config['workspaceMount'] = ''
config['workspaceFolder'] = '/workspace'
config['appPort'] = [$port]

# ── Mounts ───────────────────────────────────────────────────────────
mounts = config.get('mounts', [])

# Screenshots (at matching host path so drag-and-drop works)
screenshots_mount = f'source={home}/Desktop/Screenshots,target={home}/Desktop/Screenshots,type=bind,readonly'
mounts = [m for m in mounts if 'Desktop' not in str(m) and 'gitconfig' not in str(m) and 'ssh-auth' not in str(m) and 'SSH_AUTH_SOCK' not in str(m)]
mounts.append(screenshots_mount)

# Git config (read-only so container knows who you are)
mounts.append(f'source={home}/.gitconfig,target=/home/node/.gitconfig,type=bind,readonly')

# SSH agent socket (Docker Desktop built-in forwarding)
mounts.append('source=/run/host-services/ssh-auth.sock,target=/tmp/ssh-agent.sock,type=bind')

config['mounts'] = mounts

# ── Environment ──────────────────────────────────────────────────────
env = config.get('containerEnv', {})
env['SSH_AUTH_SOCK'] = '/tmp/ssh-agent.sock'
config['containerEnv'] = env

with open('$instance_dir/devcontainer.json', 'w') as f:
    json.dump(config, f, indent=4)
    f.write('\n')
"
}

# ── Main entry point ─────────────────────────────────────────────────────
claude-dev() {
    local port=3000
    local positional=()

    while [[ $# -gt 0 ]]; do
        case "$1" in
            -p|--port)  port="$2"; shift 2 ;;
            *)          positional+=("$1"); shift ;;
        esac
    done

    local project_dir
    project_dir="$(cd "${positional[0]:-.}" && pwd)"
    local slug
    slug="$(basename "$project_dir")"

    if [ ! -d "$_CLAUDE_DEV_DIR/template/.devcontainer" ]; then
        echo "Error: template not found. Run setup.sh first."
        return 1
    fi

    if [ ! -d "$project_dir" ]; then
        echo "Error: project directory not found: $project_dir"
        return 1
    fi

    local instance_dir="$_CLAUDE_DEV_DIR/instances/$slug"

    echo "==> Instance:  $slug"
    echo "==> Project:   $project_dir"
    echo "==> Port:      localhost:$port"
    echo ""

    _claude_dev_ensure_instance "$slug" "$port" "$project_dir"

    devcontainer up \
        --workspace-folder "$instance_dir" \
        --mount "type=bind,source=$project_dir,target=/workspace"

    devcontainer exec \
        --workspace-folder "$instance_dir" \
        claude --dangerously-skip-permissions

    # Stop container when Claude exits
    echo ""
    echo "==> Stopping container ($slug)..."
    _claude_dev_stop "$instance_dir"
}

# ── Shell access ─────────────────────────────────────────────────────────
claude-dev-shell() {
    local port=3000
    local positional=()

    while [[ $# -gt 0 ]]; do
        case "$1" in
            -p|--port)  port="$2"; shift 2 ;;
            *)          positional+=("$1"); shift ;;
        esac
    done

    local project_dir
    project_dir="$(cd "${positional[0]:-.}" && pwd)"
    local slug
    slug="$(basename "$project_dir")"
    local instance_dir="$_CLAUDE_DEV_DIR/instances/$slug"

    _claude_dev_ensure_instance "$slug" "$port" "$project_dir"

    devcontainer up \
        --workspace-folder "$instance_dir" \
        --mount "type=bind,source=$project_dir,target=/workspace"

    devcontainer exec \
        --workspace-folder "$instance_dir" \
        zsh

    # Stop container when shell exits
    echo ""
    echo "==> Stopping container ($slug)..."
    _claude_dev_stop "$instance_dir"
}

# ── List instances ───────────────────────────────────────────────────────
claude-dev-ls() {
    echo "Instances:"
    echo ""

    local found=0
    for dir in "$_CLAUDE_DEV_DIR/instances"/*/; do
        [ -d "$dir" ] || continue
        local slug
        slug="$(basename "$dir")"
        local json_file="$dir/.devcontainer/devcontainer.json"

        if [ -f "$json_file" ]; then
            local port
            port=$(python3 -c "
import json
with open('$json_file') as f:
    c = json.load(f)
ports = c.get('appPort', [])
print(ports[0] if ports else '?')
")
            local running="stopped"
            local container_id
            container_id=$(docker ps -q --filter "label=devcontainer.local_folder=$dir" 2>/dev/null)
            if [ -n "$container_id" ]; then
                running="running"
            fi

            printf "  %-25s port %-6s %s\n" "$slug" "$port" "$running"
            found=1
        fi
    done

    if [ "$found" -eq 0 ]; then
        echo "  (none)"
    fi
    echo ""
}

# ── Stop instances ───────────────────────────────────────────────────────
claude-dev-down() {
    local target="${1:-}"

    if [ -z "$target" ]; then
        echo "Stopping all instances..."
        for dir in "$_CLAUDE_DEV_DIR/instances"/*/; do
            [ -d "$dir" ] || continue
            local slug
            slug="$(basename "$dir")"
            echo "  Stopping $slug..."
            _claude_dev_stop "$dir"
        done
        echo "Done."
    else
        local dir="$_CLAUDE_DEV_DIR/instances/$target"
        if [ ! -d "$dir" ]; then
            echo "Error: instance '$target' not found"
            echo "Run claude-dev-ls to see available instances."
            return 1
        fi
        echo "Stopping $target..."
        _claude_dev_stop "$dir"
        echo "Done."
    fi
}

# ── Remove an instance ───────────────────────────────────────────────────
claude-dev-rm() {
    local target="${1:-}"

    if [ -z "$target" ]; then
        echo "Usage: claude-dev-rm <instance-name>"
        echo "Run claude-dev-ls to see available instances."
        return 1
    fi

    local dir="$_CLAUDE_DEV_DIR/instances/$target"
    if [ ! -d "$dir" ]; then
        echo "Error: instance '$target' not found"
        return 1
    fi

    echo "Stopping $target..."
    _claude_dev_stop "$dir"
    echo "Removing instance config..."
    rm -rf "$dir"
    echo "Done. (Docker volumes may persist — use 'docker volume prune' to clean up)"
}

# ── Rebuild shared image ─────────────────────────────────────────────────
claude-dev-rebuild() {
    echo "Stopping all instances..."
    claude-dev-down

    echo "Clearing instances (will be recreated on next claude-dev)..."
    rm -rf "$_CLAUDE_DEV_DIR/instances"
    mkdir -p "$_CLAUDE_DEV_DIR/instances"

    echo "Rebuild complete. Next claude-dev will build a fresh image."
}

# ── Nuclear reset ─────────────────────────────────────────────────────────
claude-dev-nuke() {
    echo "==> Stopping and removing ALL devcontainer containers..."
    docker ps -a --filter "label=devcontainer.local_folder" -q | xargs docker rm -f 2>/dev/null

    echo "==> Clearing all instances..."
    rm -rf "$_CLAUDE_DEV_DIR/instances"
    mkdir -p "$_CLAUDE_DEV_DIR/instances"

    echo "==> Pruning dangling Docker volumes..."
    docker volume prune -f

    echo ""
    echo "Done. Run claude-dev to start fresh."
}
