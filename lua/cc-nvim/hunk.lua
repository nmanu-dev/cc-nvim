local config = require("cc-nvim.config")
local diff_mod = require("cc-nvim.diff")
local git = require("cc-nvim.git")
local prompts = require("cc-nvim.prompts")
local runner = require("cc-nvim.runner")
local util = require("cc-nvim.util")

local M = {}

local function parse_hunks(diff_text)
  local hunks = {}
  local file_header = {}
  local file_path = nil
  local i = 1
  local lines = vim.split(diff_text, "\n", { plain = true })
  while i <= #lines do
    local line = lines[i]
    if line:match("^diff %-%-git ") then
      file_header = { line }
      file_path = nil
      i = i + 1
      while i <= #lines and not lines[i]:match("^@@ ") and not lines[i]:match("^diff %-%-git ") do
        table.insert(file_header, lines[i])
        local plus = lines[i]:match("^%+%+%+ b/(.+)$")
        if plus then file_path = plus end
        i = i + 1
      end
    elseif line:match("^@@ ") then
      local old_start, old_count, new_start, new_count =
        line:match("^@@ %-(%d+),?(%d*) %+(%d+),?(%d*) @@")
      old_start = tonumber(old_start) or 0
      new_start = tonumber(new_start) or 0
      old_count = (old_count == "" or old_count == nil) and 1 or tonumber(old_count)
      new_count = (new_count == "" or new_count == nil) and 1 or tonumber(new_count)
      local body = {}
      i = i + 1
      while i <= #lines do
        local b = lines[i]
        if b:match("^@@ ") or b:match("^diff %-%-git ") then break end
        table.insert(body, b)
        i = i + 1
      end
      table.insert(hunks, {
        file = file_path,
        old_start = old_start, old_count = old_count,
        new_start = new_start, new_count = new_count,
        header = vim.deepcopy(file_header),
        hunk_header = line,
        body = body,
      })
    else
      i = i + 1
    end
  end
  return hunks
end

local function format_hunk(h)
  local parts = {}
  for _, l in ipairs(h.header) do table.insert(parts, l) end
  table.insert(parts, h.hunk_header)
  for _, l in ipairs(h.body) do table.insert(parts, l) end
  return table.concat(parts, "\n") .. "\n"
end

local function open_hunk_float(title)
  if not Snacks or not Snacks.win then
    error("cc-nvim hunk view requires Snacks.win")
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
    wo = { wrap = false, number = false, signcolumn = "no" },
    bo = { filetype = "diff", modifiable = false, buftype = "nofile" },
    keys = { q = "close" },
  })
  return win
end

local function render(buf, hunk, idx, total, review_text)
  vim.bo[buf].modifiable = true
  local body = format_hunk(hunk)
  local lines = { ("# Hunk %d/%d — %s"):format(idx, total, hunk.file or "?"), "" }
  vim.list_extend(lines, vim.split(body, "\n", { plain = true }))
  table.insert(lines, "")
  table.insert(lines, "--- claude review ---")
  vim.list_extend(lines, vim.split(review_text or "(thinking…)", "\n", { plain = true }))
  table.insert(lines, "")
  table.insert(lines, "_a accept · r revert (staged) · e revise with claude · ]h/[h next/prev · q close_")
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
end

local function revert_hunk(hunk)
  local patch = format_hunk(hunk)
  local ok, err = git.apply_patch(patch, { cached = true, reverse = true })
  if not ok then return util.notify("revert failed: " .. (err or ""), vim.log.levels.ERROR) end
  util.notify("reverted hunk in " .. (hunk.file or "?") .. " (staged + working tree change reset for this hunk)")
end

local function revise_hunk(hunk, on_done)
  vim.ui.input({ prompt = "Revise this hunk with: " }, function(input)
    if not input or vim.trim(input) == "" then return end
    local file = hunk.file
    if not file then return util.notify("hunk has no file path") end
    local abs = vim.fn.getcwd() .. "/" .. file
    local file_contents = ""
    if vim.fn.filereadable(abs) == 1 then
      file_contents = table.concat(vim.fn.readfile(abs), "\n")
    end
    util.notify("asking claude to revise " .. file)
    runner.collect({
      prompt = prompts.hunk_revise(file, file_contents, format_hunk(hunk), vim.trim(input)),
      preset = "hunk_revise",
      context_label = file,
    }, function(out, err)
      if err then return util.notify(err, vim.log.levels.ERROR) end
      if not out or out == "" then return util.notify("claude returned no revision", vim.log.levels.WARN) end
      local cleaned = util.strip_preamble(out)
      diff_mod.show({
        source_path   = abs,
        proposed_text = cleaned,
        filetype      = vim.filetype.match({ filename = file }) or "",
        title         = "CcHunk revise: " .. file,
        on_accept = function()
          git.add(file)
          util.notify("revision applied + restaged: " .. file)
          if on_done then on_done() end
        end,
      })
    end)
  end)
end

function M.review()
  if not git.is_repo() then return util.notify("not a git repo", vim.log.levels.WARN) end
  local raw = git.diff_staged_raw()
  if not raw or raw == "" then return util.notify("no staged changes — `git add` first", vim.log.levels.WARN) end
  local hunks = parse_hunks(raw)
  if #hunks == 0 then return util.notify("no hunks parsed from staged diff", vim.log.levels.WARN) end

  local state = { idx = 1, reviews = {} }
  local win = open_hunk_float("CcHunk")
  local buf = win.buf

  local function load_review(idx)
    if state.reviews[idx] then return end
    state.reviews[idx] = ""
    runner.run({
      prompt = prompts.hunk_review(hunks[idx].file or "?", format_hunk(hunks[idx])),
      preset = "hunk_review",
      context_label = (hunks[idx].file or "?") .. " hunk " .. idx,
    }, {
      on_delta = function(_, accumulated)
        state.reviews[idx] = accumulated
        if state.idx == idx and vim.api.nvim_buf_is_valid(buf) then
          render(buf, hunks[idx], idx, #hunks, accumulated)
        end
      end,
      on_done = function(out, err)
        state.reviews[idx] = err and ("**Error:** " .. err) or out
        if state.idx == idx and vim.api.nvim_buf_is_valid(buf) then
          render(buf, hunks[idx], idx, #hunks, state.reviews[idx])
        end
      end,
    })
  end

  local function go(idx)
    if idx < 1 then idx = 1 end
    if idx > #hunks then idx = #hunks end
    state.idx = idx
    render(buf, hunks[idx], idx, #hunks, state.reviews[idx] or "(thinking…)")
    load_review(idx)
  end

  local function kmap(lhs, fn, desc)
    vim.keymap.set("n", lhs, fn, { buffer = buf, nowait = true, silent = true, desc = desc })
  end

  kmap("]h", function() go(state.idx + 1) end, "Next hunk")
  kmap("[h", function() go(state.idx - 1) end, "Previous hunk")
  kmap("a",  function() go(state.idx + 1) end, "Accept (advance)")
  kmap("r",  function()
    revert_hunk(hunks[state.idx])
    win:close()
  end, "Revert this hunk")
  kmap("e",  function()
    revise_hunk(hunks[state.idx], function() win:close() end)
  end, "Revise this hunk with claude")

  go(1)
end

return M
