-- Folio review in Neovim: shows the annotations an agent left on a markdown file.
-- Talks to the `folio` CLI (`check`, `review --json --positions`) and watches the sidecar,
-- so annotations appear while the agent writes them.
local cli = require("folio.cli")
local ui = require("folio.ui")
local input = require("folio.input")
local annotate = require("folio.annotate")

local M = {}
local uv = vim.uv or vim.loop

local defaults = {
  cmd = "folio",
  author = "me", -- who your replies and annotations are from
  poll_ms = 300, -- how often the sidecar is checked for changes
  mouse = true, -- clicking an annotation (or its sign) opens its card
  menu = true, -- Folio entries in the right-click menu
  -- Buffer-local keys for markdown files; set one to false to leave it unmapped.
  keys = {
    next = "]f", prev = "[f", show = "<leader>mf", accept = "<leader>ma", reject = "<leader>mx",
    reply = "<leader>mp",
    comment = "<leader>mc",   -- normal: at the cursor; visual: on the selection
    suggest = "<leader>ms",   -- visual: propose replacing the selection
    delete = "<leader>md",    -- visual: propose deleting the selection
    highlight = "<leader>mh", -- visual: flag the selection
    insert = "<leader>mi",    -- normal: propose inserting text at the cursor
  },
}
local config = vim.deepcopy(defaults)

-- Per buffer: file, sidecar, poll, items, seq, stale, warned
local state = {}

local function notify(msg, level)
  vim.notify("folio: " .. msg, level or vim.log.levels.INFO)
end

local function stop_watch(st)
  if st.poll then
    st.poll:stop()
    if not st.poll:is_closing() then st.poll:close() end
    st.poll = nil
  end
end

--- Whether the buffer holds what is saved on disk, which is what the CLI's byte offsets index.
--- Not checked for dos files and files with a BOM, where the buffer is not the bytes on disk.
local function matches_disk(buf, file)
  if vim.bo[buf].fileformat ~= "unix" or vim.bo[buf].bomb then return true end
  local f = io.open(file, "rb")
  if not f then return false end
  local disk = f:read("*a")
  f:close()
  local text = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
  return disk == text .. (vim.bo[buf].endofline and "\n" or "")
end

function M.refresh(buf)
  buf = buf == 0 and vim.api.nvim_get_current_buf() or buf
  local st = state[buf]
  if not st or not st.sidecar or not vim.api.nvim_buf_is_valid(buf) then return end

  -- Positions are byte offsets in the saved file: they only fit a buffer that matches it.
  if vim.bo[buf].modified then
    st.stale = true
    return
  end
  -- `accept` rewrites the markdown: let nvim reload the buffer (autoread) before drawing.
  pcall(vim.cmd.checktime, buf)
  if vim.bo[buf].modified then
    st.stale = true
    return
  end
  if not uv.fs_stat(st.sidecar) then
    st.items = {}
    ui.clear(buf)
    return
  end

  st.seq = st.seq + 1
  local seq, tick = st.seq, vim.api.nvim_buf_get_changedtick(buf)
  cli.json({ "review", st.file, "--json", "--positions" }, function(anns, err)
    if not vim.api.nvim_buf_is_valid(buf) or st.seq ~= seq then return end
    if vim.bo[buf].modified or vim.api.nvim_buf_get_changedtick(buf) ~= tick or not matches_disk(buf, st.file) then
      st.stale = true
      return
    end
    if not anns then
      if not st.warned then notify(err or "could not read annotations", vim.log.levels.WARN) end
      st.warned = true
      return
    end
    st.warned, st.stale = false, false
    st.anns = anns
    st.items = ui.render(buf, anns)
  end)
end

--- Draw again what was last read, e.g. to re-wrap after the window changed size.
local function redraw(buf)
  local st = state[buf]
  if st and st.anns and vim.api.nvim_buf_is_valid(buf) and not vim.bo[buf].modified then
    st.items = ui.render(buf, st.anns)
  end
end

--- Watch the sidecar by polling its stat. Directory watchers (fs_event) fail with EMFILE on
--- recent macOS, a file watcher loses the file when the CLI replaces it by renaming, and a
--- poll also notices a sidecar that does not exist yet.
local function ensure_watch(buf)
  local st = state[buf]
  if not st or st.poll or not st.sidecar then return end
  st.poll = uv.new_fs_poll()
  local started = st.poll:start(st.sidecar, config.poll_ms, vim.schedule_wrap(function()
    M.refresh(buf)
  end))
  if not started then stop_watch(st) end
end

function M.attach(buf)
  buf = buf == 0 and vim.api.nvim_get_current_buf() or buf
  if state[buf] then return end
  local file = vim.api.nvim_buf_get_name(buf)
  if file == "" or vim.bo[buf].buftype ~= "" then return end

  if vim.fn.executable(cli.cmd) == 0 then
    return notify("`" .. cli.cmd .. "` is not on PATH (set `cmd` in setup)", vim.log.levels.WARN)
  end
  local st = { file = file, items = {}, seq = 0 }
  state[buf] = st

  local map = function(lhs, rhs, desc)
    if lhs then vim.keymap.set("n", lhs, rhs, { buffer = buf, desc = desc }) end
  end
  map(config.keys.next, function() M.jump(1) end, "Folio: next annotation")
  map(config.keys.prev, function() M.jump(-1) end, "Folio: previous annotation")
  map(config.keys.show, M.show, "Folio: show annotation")
  map(config.keys.accept, M.accept, "Folio: accept annotation")
  map(config.keys.reject, M.reject, "Folio: reject annotation")
  map(config.keys.reply, M.reply, "Folio: reply")
  local function add_map(modes, lhs, kind, desc)
    if lhs then vim.keymap.set(modes, lhs, function() M.add(kind) end, { buffer = buf, desc = "Folio: " .. desc }) end
  end
  add_map({ "n", "x" }, config.keys.comment, "comment", "comment")
  add_map("x", config.keys.suggest, "replace", "suggest a replacement")
  add_map("x", config.keys.delete, "delete", "suggest deleting")
  add_map("x", config.keys.highlight, "highlight", "highlight")
  add_map("n", config.keys.insert, "insert", "suggest an insertion")
  if config.mouse then
    -- On release, so the press has already moved the cursor; a drag ends in visual mode
    -- and is left alone.
    vim.keymap.set("n", "<LeftRelease>", M.click, { buffer = buf, desc = "Folio: show the clicked annotation" })
  end

  -- `check --json` reports the sidecar path, also when the sidecar does not exist yet.
  cli.json({ "check", file, "--json" }, function(data, err)
    if not data or not data.sidecar then
      state[buf] = nil
      return notify(err or "could not find the sidecar", vim.log.levels.WARN)
    end
    st.sidecar = data.sidecar
    ensure_watch(buf)
    M.refresh(buf)
  end)
end

function M.detach(buf)
  local st = state[buf]
  if not st then return end
  stop_watch(st)
  ui.clear(buf)
  state[buf] = nil
end

local function current()
  local buf = vim.api.nvim_get_current_buf()
  return state[buf], buf
end

--- The annotation to act on: the one at the cursor, or the user's pick when several fit.
local function choose(st, verb, cb)
  local row, col = unpack(vim.api.nvim_win_get_cursor(0))
  local found = ui.candidates(st.items, row - 1, col)
  if #found == 0 then return notify("no annotation here") end
  if #found == 1 then return cb(found[1]) end
  vim.ui.select(found, { prompt = verb .. " which?", format_item = ui.describe }, function(item)
    if item then cb(item) end
  end)
end

--- Accept (applies a suggestion to the file; resolves a highlight; dismisses a comment) or
--- reject `item` in `buf`.
local function act(verb, item, buf)
  local st = state[buf]
  if not st then return end
  -- Accepting rewrites the file: unsaved changes in the buffer would clash with it.
  if verb == "accept" then
    pcall(vim.cmd.checktime, buf)
    if vim.bo[buf].modified then
      return notify("write the buffer first (:w): accepting changes the file on disk", vim.log.levels.WARN)
    end
  end
  local a = item.ann
  cli.run({ verb, st.file, a.id }, function(res, err)
    if not res or res.code ~= 0 then
      local msg = res and vim.trim((res.stderr ~= "" and res.stderr) or res.stdout) or err
      return notify(verb .. " failed: " .. msg, vim.log.levels.ERROR)
    end
    local did = a.kind == "comment" and "dismissed" or (verb == "accept" and "accepted" or "rejected")
    notify(did .. " " .. a.kind .. " " .. a.id)
    M.refresh(buf)
  end)
end

--- Reply on the thread of `item` in `buf`.
local function reply_to(item, buf)
  local st = state[buf]
  if not st then return end
  input.open({ title = "Reply to " .. item.ann.kind .. " by " .. item.ann.author }, function(text)
    cli.run({ "reply", st.file, item.ann.id, "--body=" .. text, "--author=" .. config.author, "--source=local" },
      function(res, err)
        if not res or res.code ~= 0 then
          return notify("reply failed: " .. (res and vim.trim(res.stderr) or err), vim.log.levels.ERROR)
        end
        notify("replied")
        M.refresh(buf)
      end)
  end)
end

local function resolve(verb)
  local st, buf = current()
  if not st then return notify("not a Folio buffer") end
  choose(st, verb == "accept" and "Accept" or "Reject", function(item) act(verb, item, buf) end)
end

--- Reply on the thread of the annotation at the cursor.
function M.reply()
  local st, buf = current()
  if not st then return notify("not a Folio buffer") end
  choose(st, "Reply to", function(item) reply_to(item, buf) end)
end

--- The card for `items`, with buttons that act on them in the current buffer.
local function card(items)
  local buf, win = vim.api.nvim_get_current_buf(), vim.api.nvim_get_current_win()
  ui.show(items, function(action, item)
    if vim.api.nvim_win_is_valid(win) then vim.api.nvim_set_current_win(win) end
    if action == "reply" then reply_to(item, buf) else act(action, item, buf) end
  end)
end

function M.show()
  local st = current()
  if not st then return notify("not a Folio buffer") end
  local row, col = unpack(vim.api.nvim_win_get_cursor(0))
  local items = ui.on_row(st.items, row - 1, col)
  if #items == 0 then return notify("no annotation here") end
  card(items)
end

--- A click: the card for the annotation clicked on, or for every one on the line when the
--- click was on a sign. A click anywhere else does nothing.
function M.click()
  local st = current()
  local pos = vim.fn.getmousepos()
  if not st or pos.winid ~= vim.api.nvim_get_current_win() or pos.line == 0 then return end
  local row = pos.line - 1
  local items
  if pos.wincol <= vim.fn.getwininfo(pos.winid)[1].textoff then
    items = ui.on_row(st.items, row, 0)
  else
    items = ui.at(st.items, row, vim.api.nvim_win_get_cursor(0)[2])
  end
  if #items > 0 then card(items) end
end

--- Add an annotation of `kind` for the selection (or the cursor). Replace and insert ask for the
--- new text first; the others take an optional one-line comment (a comment needs its text).
function M.add(kind)
  local st, buf = current()
  if not st then return notify("not a Folio buffer") end
  local span = annotate.span(buf)
  local needs_selection = kind ~= "comment" and kind ~= "insert"
  if needs_selection and span.text == "" then return notify("select the text first (visual mode)") end
  if kind == "insert" and span.text ~= "" then return notify("insert works at the cursor, not on a selection") end
  if kind == "replace" and span.text:find("^%s*$") then return notify("select some text to replace") end

  local function create(fields)
    fields.kind = kind
    if kind ~= "comment" and kind ~= "insert" then fields.target = span.text end
    if kind == "comment" and span.text ~= "" then fields.target = span.text end
    annotate.create(cli, st.file, buf, span, fields, config.author, function(id)
      notify("added " .. kind .. " " .. id)
      M.refresh(buf)
    end)
  end
  local function with_comment(fields)
    vim.ui.input({ prompt = "Comment (optional): " }, function(c)
      if c == nil then return end
      if c ~= "" then fields.comment = c end
      create(fields)
    end)
  end

  if kind == "comment" then
    input.open({ title = "Comment" }, function(text) create({ comment = text }) end)
  elseif kind == "replace" then
    input.open({ title = "Replace with", text = span.text, keep_space = true }, function(text)
      with_comment({ replacement = text })
    end)
  elseif kind == "insert" then
    input.open({ title = "Insert at cursor", keep_space = true }, function(text) with_comment({ replacement = text }) end)
  else
    with_comment({})
  end
end

function M.accept() resolve("accept") end
function M.reject() resolve("reject") end

function M.jump(dir)
  local st = current()
  if not st then return notify("not a Folio buffer") end
  if #st.items == 0 then return notify("no annotations") end
  local row, col = unpack(vim.api.nvim_win_get_cursor(0))
  local item = ui.neighbour(st.items, row - 1, col, dir)
  vim.api.nvim_win_set_cursor(0, { item.srow + 1, item.scol })
end

-- Right-click menu entries: menu name, modes, command, and when they show.
local MENU = {
  { "Folio:\\ Show", "a", "show", "annotation" },
  { "Folio:\\ Accept", "a", "accept", "annotation" },
  { "Folio:\\ Reject", "a", "reject", "annotation" },
  { "Folio:\\ Reply", "a", "reply", "annotation" },
  { "Folio:\\ Comment", "a", "add('comment')", "buffer" },
  { "Folio:\\ Suggest\\ replacement", "v", "add('replace')", "buffer" },
  { "Folio:\\ Suggest\\ deleting", "v", "add('delete')", "buffer" },
  { "Folio:\\ Highlight", "v", "add('highlight')", "buffer" },
}

--- Adds the Folio entries at the top of the right-click menu, shown only in Folio buffers (and
--- the annotation ones only on an annotation). The click has moved the cursor by then
--- ('mousemodel' popup_setpos, the default), so the entries act where you clicked.
function M.setup_menu(group)
  for i, m in ipairs(MENU) do
    local cmd = m[3]:find("%(") and m[3] or (m[3] .. "()")
    vim.cmd(string.format("%snoremenu 1.%d PopUp.%s <Cmd>lua require('folio').%s<CR>", m[2], 10 + i, m[1], cmd))
  end
  vim.cmd("anoremenu 1.30 PopUp.-folio- <Nop>")
  vim.api.nvim_create_autocmd("MenuPopup", {
    group = group,
    callback = function()
      local st = state[vim.api.nvim_get_current_buf()]
      local row, col = unpack(vim.api.nvim_win_get_cursor(0))
      local on_ann = st and #ui.candidates(st.items, row - 1, col) > 0
      for _, m in ipairs(MENU) do
        local show = st and (m[4] == "buffer" or on_ann)
        vim.cmd(string.format("silent! %smenu %s PopUp.%s", m[2], show and "enable" or "disable", m[1]))
      end
      vim.cmd(string.format("silent! amenu %s PopUp.-folio-", st and "enable" or "disable"))
    end,
  })
end

function M.setup(opts)
  config = vim.tbl_deep_extend("force", vim.deepcopy(defaults), opts or {})
  cli.cmd = config.cmd
  ui.define_highlights()

  local group = vim.api.nvim_create_augroup("folio", { clear = true })
  vim.api.nvim_create_autocmd("ColorScheme", { group = group, callback = ui.define_highlights })
  vim.api.nvim_create_autocmd("FileType", {
    group = group, pattern = "markdown",
    callback = function(args) M.attach(args.buf) end,
  })
  vim.api.nvim_create_autocmd({ "BufWritePost", "FileChangedShellPost" }, {
    group = group,
    callback = function(args) M.refresh(args.buf) end,
  })
  vim.api.nvim_create_autocmd({ "BufEnter", "FocusGained" }, {
    group = group,
    callback = function(args)
      if state[args.buf] then
        ensure_watch(args.buf)
        M.refresh(args.buf)
      end
    end,
  })
  vim.api.nvim_create_autocmd({ "VimResized", "WinResized" }, {
    group = group,
    callback = function()
      for buf in pairs(state) do redraw(buf) end
    end,
  })
  vim.api.nvim_create_autocmd({ "BufUnload", "BufWipeout" }, {
    group = group, callback = function(args) M.detach(args.buf) end,
  })

  vim.api.nvim_create_user_command("FolioRefresh", function() M.refresh(0) end, {})
  vim.api.nvim_create_user_command("FolioShow", M.show, {})
  vim.api.nvim_create_user_command("FolioReply", M.reply, {})
  vim.api.nvim_create_user_command("FolioComment", function() M.add("comment") end, {})
  vim.api.nvim_create_user_command("FolioAccept", M.accept, {})
  vim.api.nvim_create_user_command("FolioReject", M.reject, {})
  vim.api.nvim_create_user_command("FolioNext", function() M.jump(1) end, {})
  vim.api.nvim_create_user_command("FolioPrev", function() M.jump(-1) end, {})

  if config.menu then M.setup_menu(group) end

  -- A markdown buffer opened before setup ran (e.g. when setup runs late).
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.bo[buf].filetype == "markdown" then M.attach(buf) end
  end
end

return M
