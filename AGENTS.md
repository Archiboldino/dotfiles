# AGENTS.md

This is a [chezmoi](https://www.chezmoi.io/) source directory (`~/.local/share/chezmoi`) holding the dotfiles for a CachyOS (Arch) Linux desktop running Hyprland under uwsm. Files here are **not** used directly — chezmoi renders them into `$HOME`.

## How chezmoi maps files

Edit files in this repo, never the rendered copies in `$HOME` (they get overwritten on the next apply).

| Source name | Target |
|---|---|
| `dot_foo` | `~/.foo` |
| `private_dot_config/...` | `~/.config/...` with mode 0600/0700 |
| `executable_foo` | `foo` with +x |
| `empty_foo` | `foo`, kept even when empty |
| `create_foo` | `foo`, written only if it doesn't exist yet |
| `encrypted_foo.age` | `foo`, decrypted with age |
| `foo.tmpl` | `foo`, rendered as a Go template |
| `run_onchange_before_*.sh.tmpl` | script run before apply when its content changes |

Prefixes stack in a fixed order (e.g. `encrypted_private_id_ed25519.age`). When adding a new file, use `chezmoi add <target path>` (or `chezmoi add --encrypt` for secrets) instead of hand-crafting names. Moving a file into a new directory may require the parent's `private_` prefix too.

Useful commands:

```sh
chezmoi diff                 # what apply would change
chezmoi apply [target]       # write source -> $HOME
chezmoi re-add <target>      # pull changes made in $HOME back into source
chezmoi execute-template < file.tmpl   # test-render a template
chezmoi managed / unmanaged  # list tracked / untracked targets
```

Don't run `chezmoi apply` without the user's go-ahead — it overwrites live config. Prefer `chezmoi diff` to verify a change.

## Special files

- `.chezmoi.toml.tmpl` — chezmoi config: age encryption (identity `~/.config/chezmoi/key.txt`), `[add] secrets = "error"`, no auto-commit/push, editor `nvim`.
- `.chezmoiignore` — always skips `key.txt.age` and `AGENTS.md`; on non-Linux hosts also skips Linux-desktop-only configs (hypr, waybar, swaync, systemd, tofi, uwsm, sunsetr, yay, handlr, `mimeapps.list`, `wall.png`, `chromium-flags.conf`). Add new Linux-only configs here.
- `.chezmoiexternal.toml` — external files pulled by URL: mpv shaders (FSRCNNX, KrigBilateral, SSimDownscaler, CAS-scaled) into `~/.config/mpv/shaders/`, refreshed every 4 weeks.
- `key.txt.age` — passphrase-encrypted age identity. `run_onchange_before_decrypt-private-key.sh.tmpl` decrypts it to `~/.config/chezmoi/key.txt` on first apply.

## Secrets

- **NEVER read, write, or touch encrypted files in any way.** This covers every `*.age` file (`encrypted_*.age`, `key.txt.age`), their decrypted targets in `$HOME` (e.g. `~/.ssh/id_*`, `~/.config/fish/secrets.fish`), and the age identity `~/.config/chezmoi/key.txt`. No `cat`, `chezmoi cat`, `chezmoi edit`, `chezmoi decrypt`, `age`, re-encrypting, moving, renaming, or deleting them — even if asked to do something that would require it. Tell the user to do it themselves instead.
- Never write plaintext secrets, tokens, or private keys into this repo. If something needs to be secret, tell the user to add it with `chezmoi add --encrypt` themselves.
- Existing encrypted files: SSH keys under `dot_ssh/` (`encrypted_private_id_ed25519.age`, `encrypted_id_ed25519.pub.age`, `encrypted_private_github_rsa.age`), `private_dot_config/fish/encrypted_secrets.fish.age` (sourced by fish config for env tokens), `private_dot_config/restic/encrypted_private_pass.age` (restic repo password), `private_dot_config/subliminal/encrypted_subliminal.toml.age`, and `key.txt.age`.

## What's in here

- **Shell**: fish is the main shell (`private_dot_config/fish/`). `config.fish.tmpl` sources the CachyOS fish config on Linux, sets env and `PATH` (incl. `~/.config/scripts`); key binds and aliases live inside `if status is-interactive`. Plugins via fisher (`fish_plugins`: nvm.fish, zoxide.fish, tide); files under `functions/`, `completions/`, `conf.d/` are mostly plugin-generated — don't hand-edit those. `dot_zshrc` is secondary.
- **Hyprland** (`private_dot_config/hypr/`): `hyprland.lua` is the current, actively edited config (Lua API, `hl.*`; type stubs at `/usr/share/hypr/stubs` via `.luarc.json`). `hyprland.conf` (and `workspaces.conf`, which only it uses) is the older hyprlang config and is stale. Monitors come from hyprmoncfg: `hyprland.lua` `dofile`s `~/.config/hypr/hyprmoncfg-monitors.lua` (unmanaged, written by hyprmoncfg) if it exists; `create_monitors.lua` is an older hyprmoncfg snapshot that chezmoi only creates as `monitors.lua` when missing. Also `hypridle.conf`, `hyprlock.conf`, `hyprpaper.conf`.
- **Session**: uwsm (`uwsm/env-hyprland` sets `AQ_DRM_DEVICES` and `XCURSOR_SIZE`; `uwsm/default-id` = `hyprland-uwsm.desktop`). Session daemons run as systemd user services enabled outside this repo (waybar, swaync, hypridle, hyprpaper, hyprpolkitagent, sunsetr, gnome-keyring, syncthing, psd, hyprmoncfgd), not from `hyprland.lua`; that file only starts apps with `uwsm app -- <cmd>` (`-s b` for background ones) plus a few one-shot commands. `scripts/tofi-uwsm` launches apps from tofi through uwsm.
- **Desktop bits**: waybar (`config.jsonc` for the bars, shared module definitions in `modules.jsonc` pulled in via `include`, `style.css`, `scripts/waybar-wttr.py`), swaync, tofi launcher, sunsetr (+ `presets/`), `wall.png` wallpaper, `mimeapps.list` + handlr. The only units kept in `systemd/user/` are `reset-gamma.service`/`.timer`.
- **Scripts**: `private_dot_config/scripts/` — small shell helpers, mostly bound to Hyprland keys (screenshots, monitor/workspace moves, brightness, lock, power profiles, screen-share DND, restic backup via `start-backup`, which backs up, prunes, then checks a random 5% of repo data). New scripts need the `executable_` prefix.
- **Editor**: Neovim on LazyVim (`private_dot_config/nvim/`). Custom plugin specs go in `lua/plugins/*.lua`, settings in `lua/config/`. Lua is formatted with stylua (2 spaces, width 120 — see `stylua.toml`). `dot_ideavimrc` for JetBrains.
- **Terminal/TUI**: kitty (Tokyo Night Storm theme, quick-access terminal, launch actions), tmux, lazygit, yazi (plugins pinned in `package.toml`, custom plugin in `plugins/smart-switch.yazi`), mpv (`private_mpv/`, with scripts), qalculate, satty.
- **Other**: `dot_gitconfig` (global identity is personal; `includeIf "gitdir:~/PROG/cloudshop/"` loads `dot_gitconfig-cloudshop` with the work email), `dot_ssh/config`, `dot_docker/config.json`, yay, psd, chromium flags, restic (`restic/paths` = backup file list), subliminal (subtitle downloader).

## Conventions

- Keep edits minimal and in the style of the surrounding file; most configs are hand-tuned with commented-out alternatives kept on purpose — don't delete commented lines unless asked.
- Use templates (`.tmpl`, `{{ if eq .chezmoi.os "linux" }}`) only when content must differ per host/OS; otherwise keep files plain.
- Hardware-specific values (e.g. `AQ_DRM_DEVICES=/dev/dri/card1`, monitor descriptions) belong to this machine; don't "fix" them.
- Commit messages are short lowercase summaries, optionally prefixed with the app (`yazi: ...`, `mpv: ...`). Don't commit or push unless asked.
