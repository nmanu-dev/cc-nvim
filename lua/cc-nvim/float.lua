local config = require("cc-nvim.config")
local runner = require("cc-nvim.runner")
local util = require("cc-nvim.util")

local M = {}

local SPINNER_FRAMES = { "⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏" }

local function flatten(parts)
  local out = {}
  for _, p in ipairs(parts) do
    if type(p) == "table" then
      vim.list_extend(out, p)
    else
      vim.list_extend(out, vim.split(p, "\n", { plain = true }))
    end
  end
  return out
end

local function set_lines(buf, parts)
  if not vim.api.nvim_buf_is_valid(buf) then return end
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, flatten(parts))
  vim.bo[buf].modifiable = false
end

local function set_line(buf, row, text)
  if not vim.api.nvim_buf_is_valid(buf) then return end
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, row, row + 1, false, { text })
  vim.bo[buf].modifiable = false
end

local function start_spinner(buf, header_lines)
  if not vim.api.nvim_buf_is_valid(buf) then return function() end end
  local spinner_row = #header_lines + 1
  set_lines(buf, { header_lines, "", SPINNER_FRAMES[1] .. "  thinking…", "" })

  local stopped = false
  local i = 1
  local timer = vim.uv.new_timer()
  if not timer then return function() stopped = true end end
  timer:start(100, 100, vim.schedule_wrap(function()
    if stopped or not vim.api.nvim_buf_is_valid(buf) then return end
    i = (i % #SPINNER_FRAMES) + 1
    set_line(buf, spinner_row, SPINNER_FRAMES[i] .. "  thinking…")
  end))
  return function()
    stopped = true
    if not timer:is_closing() then timer:stop(); timer:close() end
  end
end

local function in_buf_keymap(buf, lhs, rhs, desc)
  vim.keymap.set("n", lhs, rhs, { buffer = buf, nowait = true, silent = true, desc = desc })
end

local function open_float(title)
  if not _G.Snacks or not _G.Snacks.win then
    error("cc-nvim float requires Snacks.win")
  end
  local opts = config.options.learn.float
  local win = Snacks.win({
    relative = "editor",
    position = "float",
    width = opts.width,
    height = opts.height,
    border = opts.border,
    title = " " .. title .. " ",
    title_pos = "center",
    backdrop = false,
    wo = { wrap = true, linebreak = true, conceallevel = 2, number = false, signcolumn = "no" },
    bo = { filetype = "markdown", modifiable = false, buftype = "nofile" },
    keys = {
      q = "close",
    },
  })
  return win
end

function M.show(opts)
  opts = opts or {}
  local title = opts.title or "Claude"
  local win = open_float(title)
  local buf = win.buf
  local header_lines = { "# " .. title }
  if opts.context_label and opts.context_label ~= "" then
    table.insert(header_lines, "_" .. opts.context_label .. "_")
  end
  local stop_spinner = start_spinner(buf, header_lines)
  local streaming = false
  local function scroll_to_end()
    if not win:win_valid() then return end
    local total = vim.api.nvim_buf_line_count(buf)
    pcall(vim.api.nvim_win_set_cursor, win.win, { total, 0 })
  end

  in_buf_keymap(buf, "<C-y>", function()
    local last = runner.last()
    if last and last.response then
      vim.fn.setreg("+", last.response)
      vim.fn.setreg('"', last.response)
      util.notify("response copied to clipboard")
    end
  end, "Yank response to clipboard")

  in_buf_keymap(buf, "<C-n>", function()
    local ok, notes = pcall(require, "cc-nvim.notes")
    if ok then notes.save_last() end
  end, "Save response as note")

  in_buf_keymap(buf, "<C-c>", function()
    local last = runner.last()
    if not last then return end
    win:close()
    local term = require("cc-nvim.terminal")
    local inject = require("cc-nvim.inject")
    local t = term.get()
    if not t or not t:buf_valid() then return end
    if not t:win_valid() then t:show() end
    term.with_ready(t, function()
      inject.send(t, last.prompt, { submit = false })
    end)
  end, "Continue this in the chat pane")

  in_buf_keymap(buf, "<C-r>", function()
    vim.ui.input({ prompt = "Refine with: " }, function(input)
      if not input or vim.trim(input) == "" then return end
      win:close()
      local refined = opts.prompt .. "\n\nAdditional instruction from the user: " .. vim.trim(input)
      M.show(vim.tbl_extend("force", opts, {
        prompt = refined,
        title = (opts.title or "Claude") .. " (refined)",
      }))
    end)
  end, "Refine and rerun")

  local task_id = require("cc-nvim.tasks").register({
    preset = opts.preset or "ask",
    label  = opts.context_label or opts.title or "",
    prompt = opts.prompt,
    inherit_chat = opts.inherit_chat,
  })
  runner.run({
    prompt = opts.prompt,
    preset = opts.preset,
    context_label = opts.context_label,
    inherit_chat = opts.inherit_chat,
    task_id = task_id,
  }, {
    on_delta = function(_, accumulated)
      if not vim.api.nvim_buf_is_valid(buf) then return end
      if not streaming then
        streaming = true
        stop_spinner()
      end
      set_lines(buf, { header_lines, "", accumulated })
      scroll_to_end()
    end,
    on_done = function(out, err, elapsed_ms)
      stop_spinner()
      if not vim.api.nvim_buf_is_valid(buf) then
        if opts.on_complete then opts.on_complete(out, err) end
        return
      end
      if err then
        set_lines(buf, { header_lines, "", "**Error:** " .. err })
      else
        set_lines(buf, {
          header_lines,
          "_" .. string.format("%.1fs", elapsed_ms / 1000) .. "_",
          "",
          out,
        })
        scroll_to_end()
      end
      if opts.on_complete then opts.on_complete(out, err) end
    end,
  })
end

return M
