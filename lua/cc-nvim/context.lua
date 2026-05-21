local util = require("cc-nvim.util")
local config = require("cc-nvim.config")

local M = {}

local FUNCTION_NODE_TYPES = {
  function_declaration = true,
  function_definition = true,
  function_item = true,
  method_declaration = true,
  method_definition = true,
  arrow_function = true,
  function_expression = true,
  local_function = true,
  lambda = true,
  function_call = false,
  class_declaration = true,
  class_definition = true,
}

local function truncate(text, max_kb)
  local max = max_kb * 1024
  if #text <= max then return text end
  return text:sub(1, max) .. "\n\n… [truncated]"
end

local function visual_range()
  local s = vim.fn.getpos("'<")
  local e = vim.fn.getpos("'>")
  if s[2] == 0 or e[2] == 0 then return nil end
  local sr, er = s[2], e[2]
  if sr > er then sr, er = er, sr end
  if vim.fn.mode():lower():match("v") then return sr, er end
  if vim.v.event and vim.v.event.regtype then return sr, er end
  return sr, er
end

local function in_visual_mode()
  local m = vim.api.nvim_get_mode().mode
  return m == "v" or m == "V" or m == "\22"
end

local function enclosing_function_range()
  local ok, node = pcall(vim.treesitter.get_node)
  if not ok or not node then return nil end
  while node do
    if FUNCTION_NODE_TYPES[node:type()] then
      local sr, _, er, _ = node:range()
      return sr + 1, er + 1
    end
    node = node:parent()
  end
  return nil
end

local function fallback_range(buf)
  local row = vim.api.nvim_win_get_cursor(0)[1]
  local total = vim.api.nvim_buf_line_count(buf)
  return math.max(1, row - 20), math.min(total, row + 20)
end

function M.code_context(opts)
  opts = opts or {}
  local buf = vim.api.nvim_get_current_buf()
  local sr, er
  if in_visual_mode() then
    sr, er = visual_range()
    vim.api.nvim_input("<Esc>")
  elseif opts.prefer_visual_marks then
    sr, er = visual_range()
  end
  if not sr then sr, er = enclosing_function_range() end
  if not sr then sr, er = fallback_range(buf) end
  local lines = vim.api.nvim_buf_get_lines(buf, sr - 1, er, false)
  local code = table.concat(lines, "\n")
  code = truncate(code, config.options.learn.max_code_kb)
  return {
    code = code,
    filename = util.relpath(buf) or "[no-name]",
    line_range = sr .. "-" .. er,
    filetype = vim.bo[buf].filetype or "",
    source_buf = buf,
    start_line = sr,
    end_line = er,
  }
end

function M.current_diagnostic()
  local buf = vim.api.nvim_get_current_buf()
  local row = vim.api.nvim_win_get_cursor(0)[1] - 1
  local diags = vim.diagnostic.get(buf, { lnum = row })
  if #diags == 0 then
    diags = vim.diagnostic.get(buf)
  end
  if #diags == 0 then return nil end
  local d = diags[1]
  local sev = ({ "ERROR", "WARN", "INFO", "HINT" })[d.severity] or "INFO"
  return {
    severity = sev,
    message = d.message,
    source = d.source or "lsp",
    lnum = d.lnum + 1,
    col = (d.col or 0) + 1,
  }
end

function M.git_diff_uncommitted(cb)
  vim.system({ "git", "diff" }, { cwd = vim.fn.getcwd(), text = true }, function(res)
    vim.schedule(function()
      if res.code ~= 0 then return cb(nil, res.stderr or "git diff failed") end
      local out = res.stdout or ""
      if out == "" then return cb(nil, "no uncommitted changes") end
      cb(truncate(out, config.options.learn.max_diff_kb))
    end)
  end)
end

return M
