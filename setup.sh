#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_DIR="$HOME/.claude-devcontainer"
TEMP_DIR=$(mktemp -d)

echo "==> Setting up Claude Code devcontainer..."

# ── 1. Clone Anthropic's reference devcontainer ──────────────────────────
echo "==> Cloning Anthropic's claude-code repo (sparse checkout)..."
cd "$TEMP_DIR"
git clone --depth 1 --filter=blob:none --sparse \
    https://github.com/anthropics/claude-code.git
cd claude-code
git sparse-checkout set .devcontainer

# ── 2. Install template ──────────────────────────────────────────────────
echo "==> Installing template to $CONFIG_DIR/template..."
mkdir -p "$CONFIG_DIR/template"
mkdir -p "$CONFIG_DIR/instances"
cp -r .devcontainer "$CONFIG_DIR/template/"

# ── 3. Patch init-firewall.sh ────────────────────────────────────────────
echo "==> Patching init-firewall.sh..."

FIREWALL_SCRIPT="$CONFIG_DIR/template/.devcontainer/init-firewall.sh"

# 3a. Fix ipset duplicate errors (add -exist flag so dupes are ignored)
if grep -q 'ipset add ' "$FIREWALL_SCRIPT" && ! grep -q 'ipset add -exist' "$FIREWALL_SCRIPT"; then
    sed -i.bak 's/ipset add /ipset add -exist /g' "$FIREWALL_SCRIPT"
    rm -f "${FIREWALL_SCRIPT}.bak"
    echo "  Fixed ipset duplicate handling"
fi

# 3b. Add inbound rules for dev server ports (3000-9000)
python3 << 'PYEOF'
import os

path = os.path.expanduser("~/.claude-devcontainer/template/.devcontainer/init-firewall.sh")

with open(path, "r") as f:
    content = f.read()

rule = """
# ── Allow inbound connections on dev server port range ───────────────────
iptables -A INPUT -p tcp --dport 3000:9000 -j ACCEPT
"""

marker = "# dev-server-ports-patched"

if marker not in content:
    if "iptables -P OUTPUT DROP" in content:
        content = content.replace(
            "iptables -P OUTPUT DROP",
            rule + marker + "\niptables -P OUTPUT DROP"
        )
    else:
        content += "\n" + rule + marker + "\n"

    with open(path, "w") as f:
        f.write(content)
    print("  Added INPUT ACCEPT for ports 3000-9000")
else:
    print("  Port rules already present")
PYEOF

# ── 4. Install shell functions ────────────────────────────────────────────
echo "==> Installing claude-dev.sh..."
cp "$SCRIPT_DIR/claude-dev.sh" "$CONFIG_DIR/claude-dev.sh"

# ── 5. Clean up ──────────────────────────────────────────────────────────
rm -rf "$TEMP_DIR"

echo ""
echo "============================================================"
echo "  Setup complete!"
echo "============================================================"
echo ""
echo "Add this to your ~/.zshrc (or ~/.bashrc):"
echo ""
echo "  source ~/.claude-devcontainer/claude-dev.sh"
echo ""
echo "Then:  source ~/.zshrc"
echo ""
echo "Usage:"
echo "  claude-dev ~/projects/my-app          # port 3000 (default)"
echo "  claude-dev ~/projects/my-api -p 3001  # port 3001"
echo "  claude-dev                            # current dir"
echo "  claude-dev-shell                      # shell, no Claude"
echo "  claude-dev-ls                         # list instances"
echo "  claude-dev-down                       # stop all"
echo "  claude-dev-down my-app                # stop one"
echo "  claude-dev-rm my-app                  # remove instance"
echo "  claude-dev-rebuild                    # rebuild image"
echo ""
