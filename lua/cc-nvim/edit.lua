local context = require("cc-nvim.context")
local diff = require("cc-nvim.diff")
local prompts = require("cc-nvim.prompts")
local runner = require("cc-nvim.runner")
local util = require("cc-nvim.util")

local M = {}

local function run(instruction, ctx)
  if not instruction or vim.trim(instruction) == "" then return end
  instruction = vim.trim(instruction)
  if not ctx.source_buf or not vim.api.nvim_buf_is_valid(ctx.source_buf) then
    return util.notify("no buffer to edit", vim.log.levels.WARN)
  end
  util.notify("asking claude to edit " .. ctx.filename .. ":" .. ctx.line_range)
  runner.collect({
    prompt = prompts.edit(ctx, instruction),
    preset = "edit",
    context_label = ctx.filename .. ":" .. ctx.line_range,
  }, function(out, err)
    if err then return util.notify(err, vim.log.levels.ERROR) end
    if not out or out == "" then return util.notify("claude returned no replacement", vim.log.levels.WARN) end
    local cleaned = util.strip_preamble(out)
    diff.show({
      source_buf    = ctx.source_buf,
      source_range  = { ctx.start_line, ctx.end_line },
      proposed_text = cleaned,
      filetype      = ctx.filetype,
      title         = "CcEdit: " .. instruction,
    })
  end)
end

function M.edit(instruction)
  local ctx = context.code_context()
  if instruction and vim.trim(instruction) ~= "" then return run(instruction, ctx) end
  vim.ui.input({ prompt = "Edit instruction: " }, function(input) run(input, ctx) end)
end

return M
