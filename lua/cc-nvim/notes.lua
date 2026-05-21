local config = require("cc-nvim.config")
local util = require("cc-nvim.util")
local runner = require("cc-nvim.runner")

local M = {}

local function mangle(cwd) return (cwd:gsub("[/%.]", "-")) end

local function ensure_dir(path)
  local dir = vim.fn.fnamemodify(path, ":h")
  if vim.fn.isdirectory(dir) == 1 then return true end
  return vim.fn.mkdir(dir, "p") == 1
end

function M.path()
  local rel = vim.fn.getcwd() .. "/" .. config.options.notes.path
  if ensure_dir(rel) then return rel end
  local fallback = vim.fn.expand("~/.claude/notes/" .. mangle(vim.fn.getcwd()) .. ".md")
  ensure_dir(fallback)
  return fallback
end

local function append(text)
  local path = M.path()
  local fh = io.open(path, "a")
  if not fh then
    util.notify("could not open notes file: " .. path, vim.log.levels.ERROR)
    return false
  end
  fh:write(text)
  fh:close()
  return path
end

function M.save_last()
  local last = runner.last()
  if not last then
    util.notify("no last response to save", vim.log.levels.WARN)
    return
  end
  local stamp = os.date("%Y-%m-%d %H:%M")
  local label = last.context_label and (" — " .. last.context_label) or ""
  local entry = ("\n## %s — %s%s\n\n%s\n\n---\n"):format(stamp, last.preset or "ask", label, last.response)
  local path = append(entry)
  if path then util.notify("saved to " .. vim.fn.fnamemodify(path, ":~")) end
end

function M.open()
  vim.cmd.edit(M.path())
end

local function read_recent_entries(n)
  local path = M.path()
  if vim.fn.filereadable(path) == 0 then return {} end
  local content = table.concat(vim.fn.readfile(path), "\n")
  local entries = {}
  for chunk in content:gmatch("(## [^\n]+\n.-)\n%-%-%-") do
    table.insert(entries, chunk)
  end
  if #entries <= n then return entries end
  local out = {}
  for i = #entries - n + 1, #entries do table.insert(out, entries[i]) end
  return out
end

function M.quiz_me(n)
  n = n or 3
  local entries = read_recent_entries(n)
  if #entries == 0 then
    util.notify("no notes yet — save some with <leader>an first", vim.log.levels.WARN)
    return
  end
  local body = table.concat(entries, "\n\n")
  local prompt = ([[
Here are some things I learned recently and saved to notes. Quiz me across them
to check retention: ask %d short conceptual questions (one at a time, waiting
for my answer before the next). After my answers, grade each and explain
anything I missed.

%s
]]):format(n, body)
  local term = require("cc-nvim.terminal")
  local inject = require("cc-nvim.inject")
  local t = term.get()
  if not t or not t:buf_valid() then
    util.notify("could not get claude terminal", vim.log.levels.ERROR)
    return
  end
  if not t:win_valid() then t:show() end
  term.with_ready(t, function()
    inject.send(t, prompt, { submit = false })
  end)
end

return M
