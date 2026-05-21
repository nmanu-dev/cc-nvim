local util = require("cc-nvim.util")

local M = {}

local function visual_range()
  local s = vim.fn.getpos("'<")
  local e = vim.fn.getpos("'>")
  local s_row, e_row = s[2], e[2]
  if s_row == 0 or e_row == 0 then return nil end
  if s_row > e_row then s_row, e_row = e_row, s_row end
  return s_row, e_row
end

function M.build_block()
  local s_row, e_row = visual_range()
  if not s_row then
    util.notify("no visual selection", vim.log.levels.WARN)
    return nil
  end
  local buf = vim.api.nvim_get_current_buf()
  local lines = vim.api.nvim_buf_get_lines(buf, s_row - 1, e_row, false)
  if #lines == 0 then return nil end
  local name = util.relpath(buf) or "[no-name]"
  local ft = vim.bo[buf].filetype or ""
  return ("%s:%d-%d\n```%s\n%s\n```\n"):format(name, s_row, e_row, ft, table.concat(lines, "\n"))
end

return M
