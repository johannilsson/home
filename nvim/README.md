# nvim

Simple Neovim config: file explorer, search, syntax highlighting, theme.
Config: [`.config/nvim/init.lua`](.config/nvim/init.lua)

## Install

Requires Neovim 0.10+, `git`, [ripgrep](https://github.com/BurntSushi/ripgrep)
(for text search), a C compiler (for Treesitter parsers), and a
[Nerd Font](https://www.nerdfonts.com/) in your terminal for icons.

    stow nvim
    nvim   # plugins install automatically on first start

If `~/.config/nvim` already has a config, move it away first
(`mv ~/.config/nvim ~/.config/nvim.bak`).

## Keys

Leader is **Space**.

| Keys | Action |
|---|---|
| `Ctrl+w` then arrow / `h j k l` | Move between panes (built in) |
| `:vsplit` / `:split` (or `Ctrl+w v` / `Ctrl+w s`) | Split vertically / horizontally |
| `Space e` | Toggle file explorer |
| `Space o` | Show current file in explorer |
| `Space ff` | Find files by name |
| `Space fg` | Grep text in project |
| `Space fw` | Grep word under cursor |
| `Space fb` | Open buffers |
| `Space fr` | Recent files |
| `Esc` | Clear search highlight |

In the explorer: `Enter` opens, `a` adds a file (end with `/` for a folder),
`d` deletes, `r` renames, `H` toggles hidden files, `?` shows all keys.

In search: type to filter, `Ctrl+n`/`Ctrl+p` or arrows to move, `Enter` opens,
`Ctrl+v` opens in a vertical split, `Esc` closes.
