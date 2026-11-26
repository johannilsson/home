-- A small floating editor for text that may span lines (a comment, a reply, a replacement).
local M = {}

--- Open the float. `opts`: title, text (prefilled, may be multi-line), keep_space (do not trim
--- the result: leading and trailing spaces are part of an insertion). `cb(text)` is called with
--- the trimmed text on submit (`:w` or <C-s>); nothing happens on cancel (`q`, or closing it).
function M.open(opts, cb)
  local origin, cursor = vim.api.nvim_get_current_win(), vim.api.nvim_win_get_cursor(0)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].buftype = "acwrite"
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].filetype = "markdown"
  vim.api.nvim_buf_set_name(buf, "folio-input-" .. buf)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(opts.text or "", "\n", { plain = true }))

  local width = math.min(80, vim.o.columns - 10)
  local height = math.max(math.min(vim.api.nvim_buf_line_count(buf) + 2, 14), 6)
  local win = vim.api.nvim_open_win(buf, true, {
    relative = "editor", style = "minimal", border = "rounded",
    width = width, height = height,
    row = math.floor((vim.o.lines - height) / 2) - 1, col = math.floor((vim.o.columns - width) / 2),
    title = " " .. (opts.title or "Folio") .. " ", title_pos = "center",
    footer = " <C-s> save · <Esc>q or :q cancel ", footer_pos = "center",
  })
  vim.wo[win].wrap = true
  vim.wo[win].linebreak = true

  -- Back to the window it was opened from, in normal mode with the cursor where it was
  -- (leaving insert mode would otherwise nudge it a column left).
  local function close()
    if vim.api.nvim_win_is_valid(win) then vim.api.nvim_win_close(win, true) end
    if vim.api.nvim_win_is_valid(origin) then vim.api.nvim_set_current_win(origin) end
    vim.cmd.stopinsert()
    vim.schedule(function()
      if vim.api.nvim_win_is_valid(origin) then pcall(vim.api.nvim_win_set_cursor, origin, cursor) end
    end)
  end
  local function submit()
    local raw = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
    close()
    if vim.trim(raw) == "" then return vim.notify("folio: empty, nothing saved", vim.log.levels.INFO) end
    cb(opts.keep_space and raw or vim.trim(raw))
  end

  vim.api.nvim_create_autocmd("BufWriteCmd", { buffer = buf, callback = submit })
  vim.keymap.set({ "n", "i" }, "<C-s>", submit, { buffer = buf, desc = "Folio: save" })
  vim.keymap.set("n", "q", close, { buffer = buf, desc = "Folio: cancel" })
  -- :q cancels, without E37 for the unsaved text.
  vim.api.nvim_create_autocmd("QuitPre", {
    buffer = buf, callback = function() vim.bo[buf].modified = false end,
  })
  vim.api.nvim_create_autocmd("WinClosed", {
    pattern = tostring(win), once = true,
    callback = function() vim.schedule(function() vim.cmd.stopinsert() end) end,
  })

  if opts.text and opts.text ~= "" then
    vim.cmd("normal! G$")
  else
    vim.cmd.startinsert()
  end
end

return M
