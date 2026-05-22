# Dotfiles Highlights

- **AI refactor in Neovim**: trailing comment prompt + `<leader>g/G/i/I/s/S` to run the vendored `ai-refactor` (Taelin-style) with gpt-5.1, gpt-5-1-codex-max, Gemini 3, or Sonnet 4.5. Edits apply automatically; output streams in a bottom split.
- **Install helper**: run `ai_refactor_install` (from `.zshrc`) to install bun deps in `~/.config/ai-scripts` and create `~/.local/bin/ai-refactor`.
- **Tokens**: place API keys in `~/.config/{openai,anthropic,google}.token` (and `xai.token` if needed) for the models above.
- **Portability**: `ai-scripts` lives in `~/.config/ai-scripts` under chezmoi; the shim and Neovim Lua module are tracked so new machines work after `chezmoi apply` + `ai_refactor_install`.
- **Window controls**: Hammerspoon config lives in `~/.hammerspoon/init.lua` and adds monitor-aware window focus shortcuts.
- **Mac theme switcher**: `install.sh` clones/updates `git@github.com:mct-dev/mac-theme-switcher.git`, installs the `theme-set` tooling, imports themes when missing, and applies `retro-82` by default.

## Bootstrap A New Mac

```bash
brew install chezmoi
chezmoi init --apply git@github.com:mct-dev/dotfiles.git
~/.local/share/chezmoi/install.sh
```

Theme switcher bootstrap can be customized with env vars:

```bash
THEME_SWITCHER_DEFAULT_THEME=tokyo-night ~/.local/share/chezmoi/install.sh
THEME_SWITCHER_ARCHIVE=~/Downloads/mac-theme-assets.tar.gz ~/.local/share/chezmoi/install.sh
```

After `install.sh` launches Hammerspoon, enable:

- `System Settings > Privacy & Security > Accessibility > Hammerspoon`
- `System Settings > Privacy & Security > Automation > Hammerspoon > System Events`

## Hammerspoon Shortcuts

```text
Control+Option+J      Next window on current monitor
Control+Option+K      Previous window on current monitor
Control+Option+H      Focus monitor left, restoring last-focused window there
Control+Option+L      Focus monitor right, restoring last-focused window there
Control+Option+Shift+H  Switch Space left on focused monitor
Control+Option+Shift+L  Switch Space right on focused monitor
```

The Space switching shortcuts use macOS native Control+Arrow through System Events after modifier keys are released. They avoid `hs.spaces.gotoSpace()` because that opens Mission Control.

On a single-display Mac, the monitor-focus shortcuts (`Control+Option+H/L`) no-op because there is no other monitor to focus. Window cycling and Space switching still work.
