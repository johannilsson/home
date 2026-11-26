-- Creating annotations from the buffer: what the cursor or a selection stands for, and the
-- `context_before` the CLI needs to anchor it.
local M = {}

--- The selection (while in visual mode) or the cursor, as a span in `buf`:
--- `{ row, col, erow, ecol, text }`, 0-based, `ecol` exclusive. A cursor is an empty span.
--- Leaves visual mode.
function M.span(buf)
  local mode = vim.fn.mode()
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  if not mode:match("^[vV\22]") then
    local row, col = unpack(vim.api.nvim_win_get_cursor(0))
    return { row = row - 1, col = col, erow = row - 1, ecol = col, text = "" }
  end
  local a, b = vim.fn.getpos("v"), vim.fn.getpos(".")
  local srow, scol, erow, ecol = a[2] - 1, a[3] - 1, b[2] - 1, b[3] - 1
  if srow > erow or (srow == erow and scol > ecol) then
    srow, scol, erow, ecol = erow, ecol, srow, scol
  end
  local last = lines[erow + 1]
  if mode == "V" then
    scol, ecol = 0, #last
  else
    ecol = math.min(ecol + 1 + (#last > 0 and vim.str_utf_end(last, math.min(ecol + 1, #last)) or 0), #last)
  end
  vim.api.nvim_feedkeys(vim.keycode("<Esc>"), "nx", false)
  local text = table.concat(vim.api.nvim_buf_get_text(buf, srow, scol, erow, ecol, {}), "\n")
  return { row = srow, col = scol, erow = erow, ecol = ecol, text = text }
end

--- The text before `span` that anchors it: about 30 characters, extended until `before + target`
--- occurs only once in the document (the CLI anchors on the first occurrence).
function M.context_before(buf, span)
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local whole = table.concat(lines, "\n")
  local offset = span.col
  for i = 1, span.row do offset = offset + #lines[i] + 1 end
  local before = whole:sub(1, offset)
  local haystack = whole:lower()

  local from = math.max(#before - 29, 1)
  while true do
    from = from + vim.str_utf_start(before, from)
    local needle = (before:sub(from) .. span.text):lower()
    local first = haystack:find(needle, 1, true)
    local second = first and haystack:find(needle, first + 1, true)
    if from <= 1 or not second then return before:sub(from) end
    from = math.max(from - 20, 1)
  end
end

--- Add an annotation with the CLI. `fields`: kind, target, replacement, comment.
function M.create(cli, file, buf, span, fields, author, done)
  local args = { "annotate", file, "--kind=" .. fields.kind, "--context-before=" .. M.context_before(buf, span),
    "--author=" .. author, "--source=local" }
  for _, key in ipairs({ "target", "replacement", "comment" }) do
    if fields[key] then table.insert(args, "--" .. key .. "=" .. fields[key]) end
  end
  cli.run(args, function(res, err)
    if not res or res.code ~= 0 then
      local msg = res and vim.trim((res.stderr ~= "" and res.stderr) or res.stdout) or err
      return vim.notify("folio: could not add the " .. fields.kind .. ": " .. msg, vim.log.levels.ERROR)
    end
    done(vim.trim(res.stdout))
  end)
end

return M
