local util = require("cc-nvim.util")

local M = {}

local function buf_local_keymap(buf, lhs, rhs, desc)
  vim.keymap.set("n", lhs, rhs, { buffer = buf, nowait = true, silent = true, desc = desc })
end

local function compute_hunks(orig_lines, prop_lines)
  local a = table.concat(orig_lines, "\n")
  local b = table.concat(prop_lines, "\n")
  local ok, hunks = pcall(vim.diff, a, b, { result_type = "indices" })
  if not ok or type(hunks) ~= "table" then return {} end
  return hunks
end

local function find_hunk_at(hunks, row)
  for i, h in ipairs(hunks) do
    local start_b, count_b = h[3], h[4]
    if count_b == 0 then
      if row == start_b or row == start_b + 1 then return i, h end
    else
      if row >= start_b and row <= start_b + count_b - 1 then return i, h end
    end
  end
  return nil, nil
end

local function read_source(state)
  if state.source_buf and vim.api.nvim_buf_is_valid(state.source_buf) then
    local s = state.source_range and state.source_range[1] or 1
    local e = state.source_range and state.source_range[2] or vim.api.nvim_buf_line_count(state.source_buf)
    return vim.api.nvim_buf_get_lines(state.source_buf, s - 1, e, false)
  elseif state.source_path and vim.fn.filereadable(state.source_path) == 1 then
    return vim.fn.readfile(state.source_path)
  end
  return {}
end

local function write_back(state, lines)
  if state.source_buf and vim.api.nvim_buf_is_valid(state.source_buf) then
    local s = state.source_range and state.source_range[1] or 1
    local e = state.source_range and state.source_range[2] or vim.api.nvim_buf_line_count(state.source_buf)
    vim.api.nvim_buf_set_lines(state.source_buf, s - 1, e, false, lines)
    return true
  elseif state.source_path then
    local dir = vim.fn.fnamemodify(state.source_path, ":h")
    if dir and dir ~= "" and vim.fn.isdirectory(dir) == 0 then vim.fn.mkdir(dir, "p") end
    vim.fn.writefile(lines, state.source_path)
    return true
  end
  return false
end

function M.show(opts)
  assert(opts and (opts.source_buf or opts.source_path), "diff.show: need source_buf or source_path")
  local state = {
    source_buf = opts.source_buf,
    source_path = opts.source_path,
    source_range = opts.source_range,
    on_accept = opts.on_accept,
    on_reject = opts.on_reject,
    closed = false,
  }
  local proposed_text = opts.proposed_text or ""
  local filetype = opts.filetype or ""
  local title = opts.title or "cc-nvim diff"

  local original_lines = read_source(state)
  local prop_lines = vim.split(proposed_text, "\n", { plain = true })
  if #prop_lines > 0 and prop_lines[#prop_lines] == "" then table.remove(prop_lines) end

  vim.cmd("tabnew")
  local empty_buf = vim.api.nvim_get_current_buf()

  local left_buf = vim.api.nvim_create_buf(false, true)
  vim.bo[left_buf].buftype = "nofile"
  vim.bo[left_buf].bufhidden = "wipe"
  vim.bo[left_buf].swapfile = false
  if filetype ~= "" then vim.bo[left_buf].filetype = filetype end
  vim.api.nvim_buf_set_lines(left_buf, 0, -1, false, original_lines)
  vim.bo[left_buf].modifiable = false
  pcall(vim.api.nvim_buf_set_name, left_buf, ("cc-nvim://%s/original-%d"):format(title, left_buf))
  vim.api.nvim_win_set_buf(0, left_buf)
  local left_win = vim.api.nvim_get_current_win()

  if vim.api.nvim_buf_is_valid(empty_buf) and empty_buf ~= left_buf then
    pcall(vim.api.nvim_buf_delete, empty_buf, { force = true })
  end

  vim.cmd("rightbelow vsplit")
  local right_buf = vim.api.nvim_create_buf(false, true)
  vim.bo[right_buf].buftype = "nofile"
  vim.bo[right_buf].bufhidden = "wipe"
  vim.bo[right_buf].swapfile = false
  if filetype ~= "" then vim.bo[right_buf].filetype = filetype end
  vim.api.nvim_buf_set_lines(right_buf, 0, -1, false, prop_lines)
  pcall(vim.api.nvim_buf_set_name, right_buf, ("cc-nvim://%s/proposed-%d"):format(title, right_buf))
  vim.api.nvim_win_set_buf(0, right_buf)
  local right_win = vim.api.nvim_get_current_win()

  vim.api.nvim_set_current_win(left_win)
  vim.cmd("diffthis")
  vim.api.nvim_set_current_win(right_win)
  vim.cmd("diffthis")

  local function close_diff()
    if state.closed then return end
    state.closed = true
    pcall(function()
      vim.cmd("diffoff!")
      if vim.api.nvim_buf_is_valid(left_buf)  then pcall(vim.api.nvim_buf_delete, left_buf,  { force = true }) end
      if vim.api.nvim_buf_is_valid(right_buf) then pcall(vim.api.nvim_buf_delete, right_buf, { force = true }) end
      if #vim.api.nvim_list_tabpages() > 1 then vim.cmd("tabclose") end
    end)
  end

  local function accept_all()
    if not vim.api.nvim_buf_is_valid(right_buf) then return end
    local lines = vim.api.nvim_buf_get_lines(right_buf, 0, -1, false)
    local ok = write_back(state, lines)
    close_diff()
    if ok and state.on_accept then state.on_accept(lines) end
  end

  local function reject_all()
    close_diff()
    if state.on_reject then state.on_reject() end
  end

  local function accept_hunk()
    if not vim.api.nvim_buf_is_valid(right_buf) or not vim.api.nvim_buf_is_valid(left_buf) then return end
    if vim.api.nvim_get_current_win() ~= right_win then
      return util.notify("accept-hunk: put the cursor in the proposed (right) pane", vim.log.levels.WARN)
    end
    local row = vim.api.nvim_win_get_cursor(right_win)[1]
    local orig = vim.api.nvim_buf_get_lines(left_buf, 0, -1, false)
    local prop = vim.api.nvim_buf_get_lines(right_buf, 0, -1, false)
    local _, h = find_hunk_at(compute_hunks(orig, prop), row)
    if not h then return util.notify("no hunk under cursor") end
    local start_a, count_a, start_b, count_b = h[1], h[2], h[3], h[4]
    local replacement = count_b > 0
      and vim.api.nvim_buf_get_lines(right_buf, start_b - 1, start_b - 1 + count_b, false)
      or {}
    local s_idx, e_idx
    if count_a > 0 then
      s_idx, e_idx = start_a - 1, start_a - 1 + count_a
    else
      s_idx, e_idx = start_a, start_a
    end
    vim.bo[left_buf].modifiable = true
    vim.api.nvim_buf_set_lines(left_buf, s_idx, e_idx, false, replacement)
    vim.bo[left_buf].modifiable = false
    vim.cmd("diffupdate")
  end

  local function reject_hunk()
    if not vim.api.nvim_buf_is_valid(right_buf) then return end
    if vim.api.nvim_get_current_win() ~= right_win then
      return util.notify("reject-hunk: put the cursor in the proposed (right) pane", vim.log.levels.WARN)
    end
    local ok, err = pcall(vim.cmd, "diffget")
    if not ok then return util.notify("diffget failed: " .. (err or ""), vim.log.levels.WARN) end
    vim.cmd("diffupdate")
  end

  for _, buf in ipairs({ left_buf, right_buf }) do
    buf_local_keymap(buf, "<leader>aA", accept_all,  "cc-nvim: accept all")
    buf_local_keymap(buf, "<leader>aR", reject_all,  "cc-nvim: reject all")
    buf_local_keymap(buf, "<leader>ah", accept_hunk, "cc-nvim: accept hunk under cursor")
    buf_local_keymap(buf, "<leader>ar", reject_hunk, "cc-nvim: reject hunk under cursor (diffget)")
    buf_local_keymap(buf, "q",          reject_all,  "cc-nvim: close diff (reject)")
  end

  vim.api.nvim_set_current_win(right_win)
end

return M
