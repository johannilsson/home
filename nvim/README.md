# nvim

Simple Neovim config: file explorer, search, syntax highlighting, markdown
rendering, theme.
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
| `Space mr` | Toggle markdown rendering |
| `Esc` | Clear search highlight |

## Folio review

Markdown files show the annotations an agent left with
[Folio](https://github.com/johannilsson/folio): the target text is highlighted,
proposed text appears inline where it would go (after the struck-through text it
replaces), comments appear as virtual lines under the paragraph, and a sign
marks the line. The plugin lives in [`.config/nvim/lua/folio/`](.config/nvim/lua/folio/)
and calls the `folio` CLI (`review --json --positions`, which needs a build with
[PR #156](https://github.com/johannilsson/folio/pull/156)). It polls the sidecar,
so annotations appear while the agent writes them.

Stow links files one by one here (`--no-folding`), so run `stow -R nvim` again
whenever a file is added under `lua/folio/`; until then `require` fails with
"module not found".

| Keys | Action |
|---|---|
| `]f` / `[f` | Next / previous annotation |
| `Space mf` | Show the annotations on the cursor's line (diff, comment, thread) |
| `Space ma` | Accept the annotation at the cursor: applies a suggestion, resolves a highlight, dismisses a comment |
| `Space mx` | Reject it (a comment is dismissed) |
| `Space mp` | Reply on the thread of the annotation at the cursor |
| `Space mc` | Comment: on the cursor (normal) or the selection (visual) |
| `Space ms` / `md` / `mh` | Visual: suggest replacing / deleting the selection, or highlight it |
| `Space mi` | Suggest inserting text at the cursor |
| Click | On annotated text: show that annotation. On a sign: show all on the line |
| Right-click | Folio entries at the top of the menu: show, accept, reject, reply, comment (and suggest, delete, highlight on a selection) |

The card has buttons under each annotation (Accept, Reject, Reply; Resolve for a
highlight, Dismiss for a comment). The card takes focus when it opens: click a
button, or press `a`, `x` or `r` in the annotation you want. `q`, `Esc` or leaving
the card closes it.

Also `:FolioShow`, `:FolioAccept`, `:FolioReject`, `:FolioNext`, `:FolioPrev` and
`:FolioRefresh`. Accept and reject act on the annotation the cursor is inside; when
that is not clear (several on the line) they ask which. Accept rewrites the file,
so it refuses while the buffer has unsaved changes; reject works any time. Annotations
are placed by byte offsets in the saved file, so while the buffer has unsaved
changes the marks stay as they were and refresh when you write. Replies, comments and
suggestions are written in a small float: `Ctrl+s` (or `:w`) saves, `q` cancels. They
are added as `me` / `local`; set `author` in `setup()` to change the name. The text
before the selection is used to anchor the annotation, extended until it is unique
in the file.

In the explorer: `Enter` opens, `a` adds a file (end with `/` for a folder),
`d` deletes, `r` renames, `H` toggles hidden files, `?` shows all keys.

In search: type to filter, `Ctrl+n`/`Ctrl+p` or arrows to move, `Enter` opens,
`Ctrl+v` opens in a vertical split, `Esc` closes.
