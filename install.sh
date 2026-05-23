#!/usr/bin/env bash
#
# Dotfiles install script
# Run this after cloning the dotfiles repo to set up external tools
#

set -euo pipefail

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
NC='\033[0m'

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN_DIR="$HOME/.local/bin"
THEME_SWITCHER_REPO="${THEME_SWITCHER_REPO:-git@github.com:mct-dev/mac-theme-switcher.git}"
THEME_SWITCHER_DIR="${THEME_SWITCHER_DIR:-$HOME/.local/share/mac-theme-switcher}"
THEME_SWITCHER_DEFAULT_THEME="${THEME_SWITCHER_DEFAULT_THEME:-retro-82}"
THEME_SWITCHER_ARCHIVE="${THEME_SWITCHER_ARCHIVE:-}"

info() { echo -e "${GREEN}[INFO]${NC} $1"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $1"; }
error() { echo -e "${RED}[ERROR]${NC} $1"; }

# Ensure ~/.local/bin exists
mkdir -p "$BIN_DIR"

# ---------------------------------------------------------------------------
# git-sync
# ---------------------------------------------------------------------------
install_git_sync() {
    local git_sync_repo="$SCRIPT_DIR/../git-sync"

    if [[ -f "$git_sync_repo/git-sync" ]]; then
        ln -sf "$git_sync_repo/git-sync" "$BIN_DIR/git-sync"
        info "git-sync installed to $BIN_DIR/git-sync"
    else
        warn "git-sync repo not found at $git_sync_repo"
        warn "Clone it with: git clone https://github.com/mct-dev/git-sync.git $git_sync_repo"
    fi
}

# ---------------------------------------------------------------------------
# Hammerspoon
# ---------------------------------------------------------------------------
install_hammerspoon() {
    if ! command -v brew >/dev/null 2>&1; then
        warn "Homebrew is required to install Hammerspoon"
        warn "Install Homebrew first: https://brew.sh"
        return
    fi

    if [[ ! -d "/Applications/Hammerspoon.app" ]]; then
        brew install --cask hammerspoon
    else
        info "Hammerspoon is already installed"
    fi

    open -a Hammerspoon || warn "Could not launch Hammerspoon automatically"
    configure_space_shortcuts

    info "Hammerspoon config is managed by chezmoi at ~/.hammerspoon/init.lua"
    warn "Enable Hammerspoon in System Settings > Privacy & Security > Accessibility"
}

configure_symbolic_hotkey() {
    local hotkey_id="$1"
    local ascii_code="$2"
    local key_code="$3"
    local modifiers="$4"
    local plist="$HOME/Library/Preferences/com.apple.symbolichotkeys.plist"

    mkdir -p "$(dirname "$plist")"
    if [[ ! -f "$plist" ]]; then
        /usr/libexec/PlistBuddy -c "Add :AppleSymbolicHotKeys dict" "$plist"
    elif ! /usr/libexec/PlistBuddy -c "Print :AppleSymbolicHotKeys" "$plist" >/dev/null 2>&1; then
        /usr/libexec/PlistBuddy -c "Add :AppleSymbolicHotKeys dict" "$plist"
    fi
    if ! /usr/libexec/PlistBuddy -c "Print :AppleSymbolicHotKeys:$hotkey_id" "$plist" >/dev/null 2>&1; then
        /usr/libexec/PlistBuddy -c "Add :AppleSymbolicHotKeys:$hotkey_id dict" "$plist"
    fi

    /usr/libexec/PlistBuddy -c "Set :AppleSymbolicHotKeys:$hotkey_id:enabled true" "$plist" 2>/dev/null \
        || /usr/libexec/PlistBuddy -c "Add :AppleSymbolicHotKeys:$hotkey_id:enabled bool true" "$plist"
    /usr/libexec/PlistBuddy -c "Delete :AppleSymbolicHotKeys:$hotkey_id:value" "$plist" 2>/dev/null || true
    /usr/libexec/PlistBuddy -c "Add :AppleSymbolicHotKeys:$hotkey_id:value dict" "$plist"
    /usr/libexec/PlistBuddy -c "Add :AppleSymbolicHotKeys:$hotkey_id:value:type string standard" "$plist"
    /usr/libexec/PlistBuddy -c "Add :AppleSymbolicHotKeys:$hotkey_id:value:parameters array" "$plist"
    /usr/libexec/PlistBuddy -c "Add :AppleSymbolicHotKeys:$hotkey_id:value:parameters:0 integer $ascii_code" "$plist"
    /usr/libexec/PlistBuddy -c "Add :AppleSymbolicHotKeys:$hotkey_id:value:parameters:1 integer $key_code" "$plist"
    /usr/libexec/PlistBuddy -c "Add :AppleSymbolicHotKeys:$hotkey_id:value:parameters:2 integer $modifiers" "$plist"
}

configure_space_shortcuts() {
    local activate_settings="/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings"
    local ctrl_alt_shift=$((131072 + 262144 + 524288))

    # Mission Control: 79 = Move left a Space, 81 = Move right a Space.
    configure_symbolic_hotkey 79 104 4 "$ctrl_alt_shift" # ctrl-option-shift-h
    configure_symbolic_hotkey 81 108 37 "$ctrl_alt_shift" # ctrl-option-shift-l

    defaults read com.apple.symbolichotkeys >/dev/null 2>&1 || true
    if [[ -x "$activate_settings" ]]; then
        "$activate_settings" -u >/dev/null 2>&1 || true
    fi
}

# ---------------------------------------------------------------------------
# Mac Theme Switcher
# ---------------------------------------------------------------------------
theme_switcher_has_themes() {
    local themes_dir="$HOME/.config/mac-themes/themes"
    [[ -d "$themes_dir" ]] && find "$themes_dir" -mindepth 1 -maxdepth 1 -type d | read -r
}

update_theme_switcher_repo() {
    if ! command -v git >/dev/null 2>&1; then
        warn "git is required to install mac-theme-switcher"
        return 1
    fi

    if [[ -d "$THEME_SWITCHER_DIR/.git" ]]; then
        if ! git -C "$THEME_SWITCHER_DIR" diff --quiet || ! git -C "$THEME_SWITCHER_DIR" diff --cached --quiet; then
            warn "mac-theme-switcher has local changes at $THEME_SWITCHER_DIR; skipping update"
            return 0
        fi
        git -C "$THEME_SWITCHER_DIR" pull --ff-only
        return 0
    fi

    if [[ -e "$THEME_SWITCHER_DIR" ]]; then
        warn "mac-theme-switcher path exists but is not a git repo: $THEME_SWITCHER_DIR"
        return 1
    fi

    git clone "$THEME_SWITCHER_REPO" "$THEME_SWITCHER_DIR"
}

install_theme_switcher() {
    if ! update_theme_switcher_repo; then
        warn "mac-theme-switcher was not installed"
        return
    fi

    if [[ ! -x "$THEME_SWITCHER_DIR/install.sh" ]]; then
        warn "mac-theme-switcher installer not found at $THEME_SWITCHER_DIR/install.sh"
        return
    fi

    local install_args=()
    if [[ -n "$THEME_SWITCHER_ARCHIVE" ]]; then
        if [[ -f "$THEME_SWITCHER_ARCHIVE" ]]; then
            install_args+=(--theme-archive "$THEME_SWITCHER_ARCHIVE")
        else
            warn "Theme switcher archive not found: $THEME_SWITCHER_ARCHIVE"
        fi
    elif ! theme_switcher_has_themes; then
        install_args+=(--import-theme-sources)
    fi

    install_args+=(--apply "$THEME_SWITCHER_DEFAULT_THEME")
    "$THEME_SWITCHER_DIR/install.sh" "${install_args[@]}"
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
main() {
    info "Installing dotfiles tools..."
    echo ""

    install_git_sync
    install_hammerspoon
    install_theme_switcher

    echo ""
    info "Done! Make sure $BIN_DIR is in your PATH."
}

main "$@"
