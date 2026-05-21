local util = require("cc-nvim.util")

local BPS, BPE = "\27[200~", "\27[201~"

local M = {}

local function chan_of(term)
  if not term or not term.buf or not vim.api.nvim_buf_is_valid(term.buf) then return nil end
  return vim.b[term.buf].terminal_job_id
end

function M.send(term, text, opts)
  opts = opts or {}
  local chan = chan_of(term)
  if not chan then
    util.notify("no terminal channel; is claude running?", vim.log.levels.WARN)
    return false
  end
  text = text:gsub("\r\n", "\n")
  local payload = BPS .. text .. BPE
  if opts.submit then payload = payload .. "\r" end
  vim.api.nvim_chan_send(chan, payload)
  return true
end

return M
