#!/usr/bin/env sh

export EDITOR=nvim
# Mantle opens terminal apps (btop, Neovim) with this.
export TERMINAL=xdg-terminal-exec
FULL_NAME="$(getent passwd "$USER" | cut -d: -f5 | cut -d, -f1)"
export FULL_NAME

# Tool homes
export CARGO_HOME="$HOME/.local/share/cargo"
export CARGOBIN="$CARGO_HOME/bin"
export GNUPGHOME="$HOME/.local/share/gnupg"
export MYSQL_HOST=127.0.0.1
export BIN="$HOME/.local/bin"
# uv tool executables live outside ~/.local/bin
export UV_TOOL_BIN_DIR="$HOME/.local/share/uv/bin"
export SCCACHE_CACHE_SIZE=5G
export SCCACHE_DIR=/mnt/Work/.sccache
export PLAYWRIGHT_MCP_BROWSER=chromium

# NVIDIA
if command -v nvidia-smi >/dev/null 2>&1; then
    export __GLX_VENDOR_LIBRARY_NAME=nvidia
fi

# Qt
export QT_QPA_PLATFORMTHEME=qt6ct

export PATH="$CARGOBIN:$BIN:$UV_TOOL_BIN_DIR:$HOME/.config/composer/vendor/bin:$PATH"

# Dotfiles and secrets
export DOTFILES="/mnt/Work/1Progs/Dots"
CRED_FILE="$DOTFILES/.local_secrets/credentials.sh"
if [ -r "$CRED_FILE" ]; then
    # shellcheck disable=SC1090
    . "$CRED_FILE" || printf 'Warning: failed to source %s\n' "$CRED_FILE" >&2
fi

if command -v fnm >/dev/null 2>&1; then
    eval "$(fnm env --shell=bash --use-on-cd --version-file-strategy=recursive 2>/dev/null || true)"
fi
