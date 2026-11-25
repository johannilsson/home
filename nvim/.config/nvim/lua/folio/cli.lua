-- Thin wrapper over the `folio` CLI. All calls are async; callbacks run on the main loop.
local M = {}

M.cmd = "folio"

--- Run `folio <args>` and call `cb(res)` with the vim.system result (code, stdout, stderr).
--- `res` is nil with an error message when the binary cannot be started.
function M.run(args, cb)
  local argv = { M.cmd }
  vim.list_extend(argv, args)
  local ok, err = pcall(vim.system, argv, { text = true }, function(res)
    vim.schedule(function() cb(res) end)
  end)
  if not ok then
    vim.schedule(function() cb(nil, tostring(err)) end)
  end
end

--- Like `run`, but decodes stdout as JSON: `cb(data, err)`. `check --json` prints JSON on
--- failure too (exit 3), so the exit code is not treated as an error here.
function M.json(args, cb)
  M.run(args, function(res, err)
    if not res then return cb(nil, err) end
    local ok, data = pcall(vim.json.decode, res.stdout or "")
    if not ok then
      local msg = vim.trim(res.stderr or "")
      return cb(nil, msg ~= "" and msg or ("unexpected output from folio " .. args[1]))
    end
    cb(data)
  end)
end

return M
