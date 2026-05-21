local util = require("cc-nvim.util")

local M = {}

function M.current_file()
  local rel = util.relpath(vim.api.nvim_get_current_buf())
  if not rel then
    util.notify("buffer has no file path", vim.log.levels.WARN)
    return nil
  end
  return "@" .. rel .. " "
end

return M
