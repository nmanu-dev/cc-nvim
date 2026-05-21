local config = require("cc-nvim.config")

local M = {}

local function ensure_snacks()
  if not _G.Snacks or not _G.Snacks.terminal then
    error("cc-nvim requires folke/snacks.nvim with the terminal module loaded")
  end
end

local function win_opts(position)
  local opts = config.options
  if position == "float" then
    return {
      position = "float",
      width = opts.float.width,
      height = opts.float.height,
      border = opts.float.border,
    }
  end
  local win = { position = position }
  if position == "right" or position == "left" then
    win.width = (opts[position] or {}).width or 0.4
  else
    win.height = (opts[position] or {}).height or 0.4
  end
  return win
end

local function on_buf(self)
  local buf = self.buf
  vim.keymap.set("t", "<C-w>", [[<C-\><C-n><C-w>]], {
    buffer = buf,
    desc = "Window nav prefix (passes through to normal mode)",
  })
end

local function snacks_opts(position)
  local win = win_opts(position)
  win.on_buf = on_buf
  return {
    cwd = vim.fn.getcwd(),
    count = 1,
    interactive = true,
    auto_close = true,
    env = config.options.env,
    win = win,
  }
end

function M.get(position)
  ensure_snacks()
  return Snacks.terminal.get(config.options.cmd, snacks_opts(position or config.options.position))
end

function M.toggle(position)
  ensure_snacks()
  return Snacks.terminal.toggle(config.options.cmd, snacks_opts(position or config.options.position))
end

function M.open(position)
  ensure_snacks()
  return Snacks.terminal.open(config.options.cmd, snacks_opts(position or config.options.position))
end

function M.spawn(cmd_table, position)
  ensure_snacks()
  local opts = snacks_opts(position or config.options.position)
  return Snacks.terminal.open(cmd_table, opts)
end

function M.with_ready(term, fn)
  if not term or not term.buf or not vim.api.nvim_buf_is_valid(term.buf) then
    return fn()
  end
  if vim.b[term.buf].cc_ready then return fn() end
  vim.defer_fn(function()
    if vim.api.nvim_buf_is_valid(term.buf) then
      vim.b[term.buf].cc_ready = true
    end
    fn()
  end, config.options.ready_delay_ms)
end

return M
