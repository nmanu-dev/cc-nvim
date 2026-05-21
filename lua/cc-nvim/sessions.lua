local util = require("cc-nvim.util")

local M = {}

local function mangle(cwd)
  return (cwd:gsub("[/%.]", "-"))
end

local function session_dir()
  return vim.fn.expand("~/.claude/projects/" .. mangle(vim.fn.getcwd()))
end

local function first_user_message(path)
  local fh = io.open(path, "r")
  if not fh then return nil end
  for line in fh:lines() do
    local ok, rec = pcall(vim.json.decode, line)
    if ok and type(rec) == "table" and rec.type == "user"
        and type(rec.message) == "table" and type(rec.message.content) == "string" then
      fh:close()
      local content = rec.message.content:gsub("%s+", " ")
      return content:sub(1, 80)
    end
  end
  fh:close()
  return nil
end

function M.list()
  local dir = session_dir()
  if vim.fn.isdirectory(dir) == 0 then return {} end
  local files = vim.fn.glob(dir .. "/*.jsonl", false, true)
  local items = {}
  for _, f in ipairs(files) do
    local uuid = vim.fn.fnamemodify(f, ":t:r")
    local mtime = vim.fn.getftime(f)
    local preview = first_user_message(f) or uuid
    table.insert(items, {
      uuid = uuid,
      mtime = mtime,
      label = ("%s  %s"):format(os.date("%m-%d %H:%M", mtime), preview),
    })
  end
  table.sort(items, function(a, b) return a.mtime > b.mtime end)
  return items
end

function M.pick(on_choice)
  local items = M.list()
  if #items == 0 then
    util.notify("no sessions found for this cwd", vim.log.levels.WARN)
    return
  end
  vim.ui.select(items, {
    prompt = "Claude sessions",
    format_item = function(i) return i.label end,
  }, function(choice)
    if choice then on_choice(choice) end
  end)
end

return M
