local M = {}

function M.notify(msg, level)
  vim.notify("cc-nvim: " .. msg, level or vim.log.levels.INFO)
end

function M.relpath(buf)
  local abs = vim.api.nvim_buf_get_name(buf or 0)
  if abs == "" then return nil end
  local rel = vim.fn.fnamemodify(abs, ":.")
  return rel ~= "" and rel or abs
end

-- Strip a single leading preamble line like "Here is the commit message:" and
-- any surrounding ``` fences. Used wherever we ask Claude for raw output
-- (commit msg, edit replacement, generated tests, etc.) but it slips through
-- a one-line prologue or fences anyway.
function M.strip_preamble(text)
  if not text or text == "" then return text or "" end
  local trimmed = vim.trim(text)
  local first_nl = trimmed:find("\n")
  if first_nl then
    local first_line = trimmed:sub(1, first_nl - 1)
    local lower = first_line:lower()
    if lower:match("^here'?s? .*:$")
        or lower:match("^commit message:$")
        or lower:match("^replacement:?$")
        or lower:match("^output:?$")
        or lower:match("^updated .*:$")
        or lower:match("^new .*:$") then
      trimmed = vim.trim(trimmed:sub(first_nl + 1))
    end
  end
  trimmed = trimmed:gsub("^```[%w_%-%.]*\n", ""):gsub("\n```%s*$", "")
  return trimmed
end

return M
