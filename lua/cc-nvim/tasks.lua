local config = require("cc-nvim.config")
local util = require("cc-nvim.util")

local M = {}

local registry = {}
local next_id = 0
local panel = { buf = nil, win = nil, timer = nil }
local peek = { buf = nil, win = nil, task_id = nil }

local function now() return vim.uv.hrtime() end

local function elapsed_ms(task)
  local end_t = task.finished_at or now()
  return math.floor((end_t - task.started_at) / 1e6)
end

local function fmt_elapsed(ms)
  local s = ms / 1000
  if s < 60 then return string.format("%5.1fs", s) end
  local m = math.floor(s / 60)
  local r = s - m * 60
  return string.format("%dm%02ds", m, math.floor(r))
end

function M.list()
  local out = {}
  for _, t in pairs(registry) do table.insert(out, t) end
  table.sort(out, function(a, b) return a.id < b.id end)
  return out
end

function M.get(id) return registry[id] end

function M.register(opts)
  next_id = next_id + 1
  local id = next_id
  registry[id] = {
    id = id,
    preset = opts.preset or "?",
    label = opts.label or "",
    prompt = opts.prompt or "",
    inherit_chat = opts.inherit_chat,
    output = "",
    status = "running",
    started_at = now(),
    finished_at = nil,
    job_id = nil,
    error = nil,
  }
  return id
end

function M.set_job_id(id, jobid)
  local t = registry[id]
  if t then t.job_id = jobid end
end

function M.append(id, accumulated)
  local t = registry[id]
  if not t then return end
  t.output = accumulated
end

function M.finish(id, out, err)
  local t = registry[id]
  if not t then return end
  t.output = out or t.output
  t.error = err
  t.status = err and "failed" or "done"
  t.finished_at = now()
end

function M.discard(id)
  local t = registry[id]
  if not t then return end
  if t.status == "running" and t.job_id and t.job_id > 0 then
    pcall(vim.fn.jobstop, t.job_id)
  end
  registry[id] = nil
end

function M.retry(id)
  local t = registry[id]
  if not t then return nil end
  local runner = require("cc-nvim.runner")
  local new_id = M.register({
    preset = t.preset, label = t.label .. " (retry)",
    prompt = t.prompt, inherit_chat = t.inherit_chat,
  })
  local job = runner.run({
    prompt = t.prompt,
    preset = t.preset,
    context_label = t.label,
    inherit_chat = t.inherit_chat,
    task_id = new_id,
  }, {})
  M.set_job_id(new_id, job)
  return new_id
end

local function status_glyph(t)
  if t.status == "running" then return "●" end
  if t.status == "failed"  then return "✗" end
  return "✓"
end

local function render_panel()
  if not panel.buf or not vim.api.nvim_buf_is_valid(panel.buf) then return end
  local tasks = M.list()
  local lines = { "# cc-nvim tasks  —  <CR> peek · d discard · r retry · q close", "" }
  if #tasks == 0 then
    table.insert(lines, "  (no tasks yet)")
  else
    for _, t in ipairs(tasks) do
      table.insert(lines, ("  %s  #%-3d  %-7s  %s  %-14s  %s")
        :format(status_glyph(t), t.id, t.status, fmt_elapsed(elapsed_ms(t)), t.preset, t.label))
    end
  end
  vim.bo[panel.buf].modifiable = true
  vim.api.nvim_buf_set_lines(panel.buf, 0, -1, false, lines)
  vim.bo[panel.buf].modifiable = false
end

local function render_peek()
  if not peek.buf or not vim.api.nvim_buf_is_valid(peek.buf) or not peek.task_id then return end
  local t = registry[peek.task_id]
  if not t then return end
  local lines = {
    ("# task #%d — %s"):format(t.id, t.preset),
    ("_%s · %s · %s_"):format(t.status, fmt_elapsed(elapsed_ms(t)), t.label),
    "",
  }
  if t.error then table.insert(lines, "**Error:** " .. t.error) end
  vim.list_extend(lines, vim.split(t.output or "", "\n", { plain = true }))
  vim.bo[peek.buf].modifiable = true
  vim.api.nvim_buf_set_lines(peek.buf, 0, -1, false, lines)
  vim.bo[peek.buf].modifiable = false
end

local function task_id_on_line(row)
  -- panel rows: 1=heading, 2=blank, tasks start at row 3 (1-indexed)
  if row < 3 then return nil end
  local tasks = M.list()
  local idx = row - 2
  local t = tasks[idx]
  return t and t.id or nil
end

local function close_peek()
  if peek.win and pcall(vim.api.nvim_win_is_valid, peek.win) and vim.api.nvim_win_is_valid(peek.win) then
    pcall(vim.api.nvim_win_close, peek.win, true)
  end
  peek.win, peek.buf, peek.task_id = nil, nil, nil
end

local function open_peek(id)
  close_peek()
  peek.task_id = id
  if not Snacks or not Snacks.win then
    util.notify("peek requires Snacks.win")
    return
  end
  local opts = config.options.learn.float
  local win = Snacks.win({
    relative = "editor",
    position = "float",
    width = opts.width,
    height = opts.height,
    border = opts.border,
    title = " task #" .. id .. " ",
    title_pos = "center",
    backdrop = false,
    wo = { wrap = true, linebreak = true, conceallevel = 2, number = false, signcolumn = "no" },
    bo = { filetype = "markdown", modifiable = false, buftype = "nofile" },
    keys = { q = "close" },
  })
  peek.buf = win.buf
  peek.win = win.win
  render_peek()
end

local function stop_timer()
  local t = panel.timer
  panel.timer = nil
  if t then
    if not t:is_closing() then t:stop(); t:close() end
  end
end

local function start_timer()
  stop_timer()
  local t = vim.uv.new_timer()
  if not t then return end
  panel.timer = t
  t:start(1000, 1000, vim.schedule_wrap(function()
    if not panel.buf or not vim.api.nvim_buf_is_valid(panel.buf) then
      stop_timer()
      return
    end
    render_panel()
    if peek.task_id then render_peek() end
  end))
end

function M.close()
  stop_timer()
  close_peek()
  if panel.win and pcall(vim.api.nvim_win_is_valid, panel.win) and vim.api.nvim_win_is_valid(panel.win) then
    pcall(vim.api.nvim_win_close, panel.win, true)
  end
  panel.win, panel.buf = nil, nil
end

function M.open()
  if panel.win and pcall(vim.api.nvim_win_is_valid, panel.win) and vim.api.nvim_win_is_valid(panel.win) then
    return vim.api.nvim_set_current_win(panel.win)
  end
  vim.cmd("botright split")
  vim.cmd("resize 12")
  panel.buf = vim.api.nvim_create_buf(false, true)
  panel.win = vim.api.nvim_get_current_win()
  vim.bo[panel.buf].buftype = "nofile"
  vim.bo[panel.buf].bufhidden = "wipe"
  vim.bo[panel.buf].swapfile = false
  vim.bo[panel.buf].filetype = "markdown"
  vim.wo[panel.win].number = false
  vim.wo[panel.win].signcolumn = "no"
  vim.wo[panel.win].wrap = false
  pcall(vim.api.nvim_buf_set_name, panel.buf, "cc-nvim://tasks")
  vim.api.nvim_win_set_buf(panel.win, panel.buf)

  local function kmap(lhs, fn, desc)
    vim.keymap.set("n", lhs, fn, { buffer = panel.buf, nowait = true, silent = true, desc = desc })
  end
  kmap("<CR>", function()
    local row = vim.api.nvim_win_get_cursor(panel.win)[1]
    local id = task_id_on_line(row)
    if id then open_peek(id) end
  end, "Peek task")
  kmap("d", function()
    local row = vim.api.nvim_win_get_cursor(panel.win)[1]
    local id = task_id_on_line(row)
    if id then M.discard(id); render_panel() end
  end, "Discard task")
  kmap("r", function()
    local row = vim.api.nvim_win_get_cursor(panel.win)[1]
    local id = task_id_on_line(row)
    if id then M.retry(id); render_panel() end
  end, "Retry task")
  kmap("q", M.close, "Close panel")

  vim.api.nvim_create_autocmd("WinClosed", {
    buffer = panel.buf,
    once = true,
    callback = function() stop_timer(); close_peek() end,
  })

  render_panel()
  start_timer()
end

function M.toggle()
  if panel.win and pcall(vim.api.nvim_win_is_valid, panel.win) and vim.api.nvim_win_is_valid(panel.win) then
    M.close()
  else
    M.open()
  end
end

return M
