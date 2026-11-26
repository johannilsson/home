-- Drawing annotations in a buffer, finding the one under the cursor, and the detail card.
local M = {}

local ns = vim.api.nvim_create_namespace("folio")
local ICON = { replace = "~", delete = "-", insert = "+", comment = "●", highlight = "▎" }
local TARGET_HL = { replace = "FolioReplace", delete = "FolioDelete", highlight = "FolioHighlight", comment = "FolioCommentSpan" }

--- Highlight groups, derived from the colorscheme so they follow light/dark changes.
function M.define_highlights()
  local function get(name)
    local ok, hl = pcall(vim.api.nvim_get_hl, 0, { name = name, link = false })
    return ok and hl or {}
  end
  local function derive(name, from, extra)
    vim.api.nvim_set_hl(0, name, vim.tbl_extend("force", get(from), extra or {}))
  end
  -- Read like a diff: removed text red and struck through, added text green.
  -- The diff backgrounds alone are faint in many themes, so the text is coloured too.
  local removed = get("DiagnosticError").fg or get("Removed").fg
  local added = get("Added").fg or get("DiagnosticOk").fg
  derive("FolioDelete", "DiffDelete", { fg = removed, strikethrough = true })
  derive("FolioReplace", "DiffDelete", { fg = removed, strikethrough = true })
  derive("FolioHighlight", "DiffText", {})
  derive("FolioAdded", "DiffAdd", { fg = added, bold = true })
  derive("FolioNote", "DiagnosticInfo", {})
  -- A commented span: underlined in the note colour, the text itself left as it is.
  vim.api.nvim_set_hl(0, "FolioCommentSpan", { underline = true, sp = get("DiagnosticInfo").fg })
  derive("FolioWarn", "DiagnosticWarn", {})
  derive("FolioButton", "DiagnosticInfo", { bold = true })
end

--- Byte offset of the start of every line, as the CLI counts them in the saved file.
local function line_starts(buf)
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local eol = vim.bo[buf].fileformat == "dos" and 2 or 1
  local at = vim.bo[buf].bomb and 3 or 0
  local starts = {}
  for i, line in ipairs(lines) do
    starts[i] = at
    at = at + #line + eol
  end
  return starts, lines
end

--- (row, col), both 0-based, of byte `offset` in the file; clamped into the buffer.
local function locate(starts, lines, offset)
  local lo, hi = 1, #starts
  while lo < hi do
    local mid = math.ceil((lo + hi) / 2)
    if starts[mid] <= offset then lo = mid else hi = mid - 1 end
  end
  return lo - 1, math.min(offset - starts[lo], #lines[lo])
end

--- `text` broken into lines of at most `width` display cells, at spaces where it can be and
--- inside a word when one is longer than a line. Line breaks in `text` are kept.
local function wrap(text, width)
  local out = {}
  for para in (text .. "\n"):gmatch("(.-)\r?\n") do
    local line = ""
    for word in para:gmatch("%S+") do
      while vim.fn.strdisplaywidth(word) > width do
        if line ~= "" then table.insert(out, line); line = "" end
        local head = vim.fn.strcharpart(word, 0, width)
        table.insert(out, head)
        word = word:sub(#head + 1)
      end
      if line == "" then
        line = word
      elseif vim.fn.strdisplaywidth(line .. " " .. word) <= width then
        line = line .. " " .. word
      else
        table.insert(out, line)
        line = word
      end
    end
    table.insert(out, line)
  end
  return out
end

--- `text` as virtual lines: `first` before its first line, `rest` (the hanging indent) before the others.
local function block(first, rest, text, hl, width)
  local out = {}
  for i, line in ipairs(wrap(text, width - vim.fn.strdisplaywidth(first))) do
    table.insert(out, { { (i == 1 and first or rest) .. line, hl } })
  end
  return out
end

--- The lines drawn under an annotation: the comment with its thread size. (Added text is
--- drawn inline, where it would go.)
local function virtual_lines(a, width)
  local out = {}
  if a.comment and a.comment ~= "" then
    local replies = a.replies and #a.replies > 0 and (" (+" .. #a.replies .. ")") or ""
    local who = a.author and (a.author .. ": ") or ""
    vim.list_extend(out, block("  " .. ICON.comment .. " ", "    ", who .. a.comment .. replies, "FolioNote", width))
  end
  return out
end

--- Cells available for text in the window showing `buf` (virtual lines start after the sign
--- and number columns).
local function text_width(buf)
  local win = vim.fn.bufwinid(buf)
  local width = vim.o.columns - 4
  if win ~= -1 then
    local info = vim.fn.getwininfo(win)[1]
    width = info.width - info.textoff - 1
  end
  return math.max(width, 20)
end

--- Draw `anns` (the CLI's `review --json --positions`) in `buf`. Returns the drawn items in
--- document order and how many did not anchor.
function M.render(buf, anns)
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  local starts, lines = line_starts(buf)
  local width = text_width(buf)
  local items, unanchored = {}, 0

  for _, a in ipairs(anns) do
    if a.anchored and a.start and #starts > 0 then
      local srow, scol = locate(starts, lines, a.start)
      local erow, ecol = locate(starts, lines, a["end"])
      local item = { ann = a, srow = srow, scol = scol, erow = erow, ecol = ecol }
      table.insert(items, item)

      local hl = TARGET_HL[a.kind]
      if hl and (erow > srow or ecol > scol) then
        vim.api.nvim_buf_set_extmark(buf, ns, srow, scol, { end_row = erow, end_col = ecol, hl_group = hl, priority = 200 })
      end
      vim.api.nvim_buf_set_extmark(buf, ns, srow, 0, {
        sign_text = ICON[a.kind] or "?",
        sign_hl_group = a.kind == "delete" and "FolioDelete" or "FolioNote",
      })
      -- A comment on no text: mark the point it is anchored at.
      if a.kind == "comment" and erow == srow and ecol == scol then
        vim.api.nvim_buf_set_extmark(buf, ns, srow, scol, {
          virt_text = { { "●", "FolioNote" } }, virt_text_pos = "inline", right_gravity = false,
        })
      end
      -- The added text, in the line where it would go: after the struck-through target of a
      -- replace, at the insertion point of an insert. Line breaks in it show as ↵.
      if (a.kind == "replace" or a.kind == "insert") and (a.replacement or "") ~= "" then
        vim.api.nvim_buf_set_extmark(buf, ns, erow, ecol, {
          virt_text = { { (a.replacement:gsub("\r?\n", "↵")), "FolioAdded" } },
          virt_text_pos = "inline", right_gravity = false,
        })
      end
      local vlines = virtual_lines(a, width)
      if #vlines > 0 then
        vim.api.nvim_buf_set_extmark(buf, ns, erow, 0, { virt_lines = vlines })
      end
    else
      unanchored = unanchored + 1
    end
  end

  if unanchored > 0 and #lines > 0 then
    local label = unanchored == 1 and "1 Folio annotation no longer anchors"
      or (unanchored .. " Folio annotations no longer anchor")
    vim.api.nvim_buf_set_extmark(buf, ns, 0, 0, { virt_text = { { "  ⚠ " .. label, "FolioWarn" } } })
  end

  table.sort(items, function(x, y)
    if x.srow ~= y.srow then return x.srow < y.srow end
    return x.scol < y.scol
  end)
  return items, unanchored
end

function M.clear(buf)
  if vim.api.nvim_buf_is_valid(buf) then vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1) end
end

--- The item under the cursor: the narrowest span containing it, else the first on its line.
function M.under_cursor(items, row, col)
  local best, best_size
  for _, it in ipairs(items) do
    local inside = (row > it.srow or (row == it.srow and col >= it.scol))
      and (row < it.erow or (row == it.erow and col <= it.ecol))
    if inside then
      local size = (it.erow - it.srow) * 1000 + (it.ecol - it.scol)
      if not best or size < best_size then best, best_size = it, size end
    end
  end
  if best then return best end
  for _, it in ipairs(items) do
    if row >= it.srow and row <= it.erow then return it end
  end
end

--- The items whose span contains (row, col), the narrowest first. A span's end counts, so a
--- click on text drawn inline after it (a replacement, an insertion) finds it.
function M.at(items, row, col)
  local out = {}
  for _, it in ipairs(items) do
    if (row > it.srow or (row == it.srow and col >= it.scol))
      and (row < it.erow or (row == it.erow and col <= it.ecol)) then
      table.insert(out, it)
    end
  end
  table.sort(out, function(x, y)
    return (x.erow - x.srow) * 1000 + (x.ecol - x.scol) < (y.erow - y.srow) * 1000 + (y.ecol - y.scol)
  end)
  return out
end

--- The items an action at the cursor could mean: those whose span contains the cursor, or when
--- none does, those on its line.
function M.candidates(items, row, col)
  local inside, on_row = {}, {}
  for _, it in ipairs(items) do
    if row >= it.srow and row <= it.erow then
      table.insert(on_row, it)
      if (row > it.srow or col >= it.scol) and (row < it.erow or col <= it.ecol) then table.insert(inside, it) end
    end
  end
  return #inside > 0 and inside or on_row
end

--- One line saying what an annotation is, for a choice list.
function M.describe(item)
  local a = item.ann
  local what = a.target or a.replacement or a.comment or ""
  what = what:gsub("%s+", " ")
  if vim.fn.strdisplaywidth(what) > 50 then what = vim.fn.strcharpart(what, 0, 49) .. "…" end
  return string.format("%s · %s · %s", a.kind, a.author, what)
end

--- Every item on the cursor's line (an annotation spanning lines counts on each), the one
--- under the cursor first, then the rest in document order.
function M.on_row(items, row, col)
  local first = M.under_cursor(items, row, col)
  if not first then return {} end
  local out = { first }
  for _, it in ipairs(items) do
    if it ~= first and row >= it.srow and row <= it.erow then table.insert(out, it) end
  end
  return out
end

--- The next (dir = 1) or previous (dir = -1) item from the cursor, wrapping around.
function M.neighbour(items, row, col, dir)
  if #items == 0 then return nil end
  local function before(it) return it.srow < row or (it.srow == row and it.scol < col) end
  if dir > 0 then
    for _, it in ipairs(items) do
      if not before(it) and not (it.srow == row and it.scol == col) then return it end
    end
    return items[1]
  end
  for i = #items, 1, -1 do
    if before(items[i]) then return items[i] end
  end
  return items[#items]
end

local function quote(text)
  local out = {}
  for line in (text .. "\n"):gmatch("(.-)\r?\n") do table.insert(out, "> " .. line) end
  return out
end

--- The annotation as markdown lines for the card.
function M.card_lines(a)
  local lines = { string.format("**%s** · %s/%s · %s", a.kind, a.source, a.author, a.created or ""), "" }
  local function prefixed(sign, text)
    local out = {}
    for line in (text .. "\n"):gmatch("(.-)\r?\n") do table.insert(out, sign .. " " .. line) end
    return out
  end
  if a.kind == "replace" or a.kind == "delete" or a.kind == "insert" then
    table.insert(lines, "```diff")
    if a.target and a.target ~= "" then vim.list_extend(lines, prefixed("-", a.target)) end
    if a.replacement and a.replacement ~= "" then vim.list_extend(lines, prefixed("+", a.replacement)) end
    table.insert(lines, "```")
    table.insert(lines, "")
  elseif a.target and a.target ~= "" then
    vim.list_extend(lines, quote(a.target))
    table.insert(lines, "")
  end
  if a.comment and a.comment ~= "" then
    vim.list_extend(lines, vim.split(a.comment, "\n", { plain = true }))
    table.insert(lines, "")
  end
  for _, r in ipairs(a.replies or {}) do
    table.insert(lines, string.format("↳ **%s** · %s", r.author, r.created or ""))
    vim.list_extend(lines, vim.split(r.body, "\n", { plain = true }))
  end
  while lines[#lines] == "" do table.remove(lines) end
  return lines
end

-- The card's buttons per kind: label, key, and the action it asks for.
local BUTTONS = {
  replace = { { "Accept", "a", "accept" }, { "Reject", "x", "reject" }, { "Reply", "r", "reply" } },
  highlight = { { "Resolve", "a", "accept" }, { "Reject", "x", "reject" }, { "Reply", "r", "reply" } },
  comment = { { "Dismiss", "x", "reject" }, { "Reply", "r", "reply" } },
}
BUTTONS.delete, BUTTONS.insert = BUTTONS.replace, BUTTONS.replace

--- The line of buttons for `a`, and the byte range of each in it.
local function button_line(a)
  local text, spans = "", {}
  for i, b in ipairs(BUTTONS[a.kind] or {}) do
    if i > 1 then text = text .. "   " end
    local label = b[1] .. " (" .. b[2] .. ")"
    table.insert(spans, { from = #text, to = #text + #label, key = b[2], action = b[3] })
    text = text .. label
  end
  return text, spans
end

local card_ns = vim.api.nvim_create_namespace("folio_card")

--- The card for `items`. With `on_action`, each annotation gets a line of buttons and the card
--- takes focus: click a button, or press its key (it acts on the annotation the cursor is in).
--- The card closes, then `on_action(action, item)` runs with "accept", "reject" or "reply".
function M.show(items, on_action)
  local lines, entries = {}, {}
  for i, item in ipairs(items) do
    if i > 1 then vim.list_extend(lines, { "", "---", "" }) end
    vim.list_extend(lines, M.card_lines(item.ann))
    if on_action then
      local text, spans = button_line(item.ann)
      if text ~= "" then
        vim.list_extend(lines, { "", text })
        table.insert(entries, { text = text, spans = spans, item = item })
      end
    end
  end
  local fbuf, fwin = vim.lsp.util.open_floating_preview(lines, "markdown", {
    border = "rounded", max_width = 80, wrap = true, focus_id = "folio_card",
  })
  if not on_action or #entries == 0 then return end

  -- Find the button lines in the card as drawn (markdown can be reflowed when it is shown).
  local drawn, from, found = vim.api.nvim_buf_get_lines(fbuf, 0, -1, false), 1, {}
  for _, e in ipairs(entries) do
    for r = from, #drawn do
      if drawn[r] == e.text then
        table.insert(found, { row = r - 1, spans = e.spans, item = e.item })
        from = r + 1
        break
      end
    end
  end
  vim.api.nvim_buf_clear_namespace(fbuf, card_ns, 0, -1)
  for _, f in ipairs(found) do
    for _, sp in ipairs(f.spans) do
      vim.api.nvim_buf_set_extmark(fbuf, card_ns, f.row, sp.from, { end_col = sp.to, hl_group = "FolioButton" })
    end
  end

  local function run(sp, item)
    if vim.api.nvim_win_is_valid(fwin) then vim.api.nvim_win_close(fwin, true) end
    on_action(sp.action, item)
  end
  local opts = { buffer = fbuf, nowait = true, silent = true }
  for _, key in ipairs({ "a", "x", "r" }) do
    vim.keymap.set("n", key, function()
      -- the annotation the cursor is in: the first whose buttons are at or below it
      local row = vim.api.nvim_win_get_cursor(0)[1] - 1
      for _, f in ipairs(found) do
        if f.row >= row then
          for _, sp in ipairs(f.spans) do
            if sp.key == key then return run(sp, f.item) end
          end
          return
        end
      end
    end, opts)
  end
  vim.keymap.set("n", "<LeftRelease>", function()
    local pos = vim.fn.getmousepos()
    if pos.winid ~= fwin then return end
    for _, f in ipairs(found) do
      if f.row == pos.line - 1 then
        for _, sp in ipairs(f.spans) do
          if pos.column - 1 >= sp.from and pos.column - 1 < sp.to then return run(sp, f.item) end
        end
      end
    end
  end, opts)
  vim.keymap.set("n", "<Esc>", function() vim.api.nvim_win_close(fwin, true) end, opts)

  -- Focused, so its keys work straight away; it closes when you leave it.
  vim.api.nvim_set_current_win(fwin)
  vim.api.nvim_create_autocmd("WinLeave", {
    buffer = fbuf, once = true,
    callback = function()
      vim.schedule(function()
        if vim.api.nvim_win_is_valid(fwin) then vim.api.nvim_win_close(fwin, true) end
      end)
    end,
  })
end

return M
