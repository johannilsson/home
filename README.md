# home

Dotfiles, managed with [GNU Stow](https://www.gnu.org/software/stow/).

Each top-level directory is a package that mirrors `$HOME`.
`stow fish` symlinks `fish/.config/fish/...` to `~/.config/fish/...`.
`.stowrc` sets `--no-folding`, so only files are linked, never whole directories
(tools like fisher write into `~/.config/fish` and must not write into this repo).

## Install

    xcode-select --install   # C compiler, needed by Neovim's Treesitter
    cd ~/projects/private/home2
    brew bundle              # tools, Ghostty and the font from the Brewfile
    stow fish ghostty tmux git nvim

Preview first with `stow -nv <package>`.

Settings that apps keep in macOS preferences instead of a file are written by
[`macos/defaults.sh`](macos/defaults.sh) (not a stow package). Quit the apps it
sets, then run it once:

    sh macos/defaults.sh

It sets Rex's Option key: the right one sends Alt, the left one types special
characters, the same as `macos-option-as-alt = right` in the Ghostty config.

## Neovim

See [`nvim/README.md`](nvim/README.md) for install notes and key bindings.

## Light/dark theme

The terminal and prompt follow the macOS appearance.

- **Ghostty** (`ghostty/.config/ghostty/config`): `theme = light:...,dark:...`
  switches the theme with the OS.
- **Tide prompt** (`fish/.config/fish/conf.d/tide_adaptive.fish`): overrides
  Tide's colors for the current shell.
  - Foregrounds use ANSI palette colors, so they follow the Ghostty theme.
  - Segment backgrounds are picked from the macOS appearance (`1C1C1C` dark,
    `EAEEF2` light), because no ANSI color works as a subtle background in
    both themes. They are re-checked before every prompt, so open shells follow
    the OS.
  - Variables are exported (`set -gx`), not just global: Tide renders the prompt
    in a background fish process that only inherits exported and universal
    variables. With `set -g` the overrides are silently ignored.
  - The overrides shadow Tide's universal variables, which `fish_variables`
    keeps (untracked). Delete the file to get the original colors back.

If the backgrounds and text colors disagree, the Ghostty theme and the macOS
appearance are out of sync (for example a pinned `theme`).

## Secrets

Never commit them. Machine-local values go in untracked files such as
`~/.config/fish/local.env` (sourced by `config.fish`).

## Git identities

`git/.gitconfig` contains no name, email or directory names. It only includes
`~/.gitconfig-local`, which is untracked and holds the default identity plus
all `includeIf` rules (so employer and client directory names stay private).

| File                    | Purpose                                         | Example                          |
| ----------------------- | ----------------------------------------------- | -------------------------------- |
| `~/.gitconfig-local`    | default identity and the `includeIf` rules      | `.gitconfig-local.example`       |
| `~/.gitconfig-private`  | personal projects                               | `.gitconfig-private.example`     |
| `~/.gitconfig-work`     | employer; nests per-client `includeIf` rules    | `.gitconfig-work.example`        |
| `~/.gitconfig-work-<x>` | one client                                      | `.gitconfig-work-client.example` |

On a new machine, copy each `*.example` to `~/` (dropping `.example`) and edit.
Check what applies with `git config --show-origin --get user.email`.
