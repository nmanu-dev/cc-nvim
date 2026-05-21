local config = require("cc-nvim.config")
local context = require("cc-nvim.context")
local diff = require("cc-nvim.diff")
local prompts = require("cc-nvim.prompts")
local runner = require("cc-nvim.runner")
local util = require("cc-nvim.util")

local M = {}

local function open_result_float(title, body, on_refine)
  if not Snacks or not Snacks.win then
    util.notify(body)
    return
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
    wo = { wrap = true, linebreak = true, number = false, signcolumn = "no" },
    bo = { filetype = "markdown", modifiable = false, buftype = "nofile" },
    keys = { q = "close" },
  })
  local buf = win.buf
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, vim.split(body, "\n", { plain = true }))
  vim.bo[buf].modifiable = false
  if on_refine then
    vim.keymap.set("n", "<leader>ar", function()
      win:close()
      on_refine()
    end, { buffer = buf, nowait = true, silent = true, desc = "Refine with claude" })
  end
end

local function run_tests(resolver, test_path, after)
  if not resolver.cmd or resolver.cmd == "" then
    return util.notify("no test cmd configured for this filetype")
  end
  util.notify("running " .. resolver.cmd)
  local argv = vim.split(resolver.cmd, "%s+")
  vim.system(argv, { cwd = vim.fn.getcwd(), text = true }, function(res)
    vim.schedule(function()
      local ok = (res.code == 0)
      local out = (res.stdout or "") .. (res.stderr or "")
      after(ok, out)
    end)
  end)
  _ = test_path
end

function M.run()
  local ctx = context.code_context()
  local ft = ctx.filetype
  local resolver = config.options.test.resolvers[ft]
  if not resolver then
    return util.notify("no test resolver for filetype `" .. ft .. "` — set config.test.resolvers." .. ft, vim.log.levels.WARN)
  end
  if not ctx.filename or ctx.filename == "[no-name]" then
    return util.notify("current buffer has no filename", vim.log.levels.WARN)
  end
  local test_path = resolver.test_path(ctx.filename)
  local existing = ""
  if vim.fn.filereadable(test_path) == 1 then
    existing = table.concat(vim.fn.readfile(test_path), "\n")
  end

  util.notify("asking claude to generate tests → " .. test_path)
  runner.collect({
    prompt = prompts.tests(ctx, existing, resolver.framework),
    preset = "tests",
    context_label = ctx.filename .. " → " .. test_path,
  }, function(out, err)
    if err then return util.notify(err, vim.log.levels.ERROR) end
    if not out or out == "" then return util.notify("claude returned no tests", vim.log.levels.WARN) end
    local cleaned = util.strip_preamble(out)
    diff.show({
      source_path   = test_path,
      proposed_text = cleaned,
      filetype      = ft,
      title         = "CcTest: " .. test_path,
      on_accept = function()
        run_tests(resolver, test_path, function(ok, output)
          local title = ok and ("CcTest pass — " .. resolver.cmd) or ("CcTest FAIL — " .. resolver.cmd)
          local refine
          if not ok then
            refine = function()
              local fresh_existing = ""
              if vim.fn.filereadable(test_path) == 1 then
                fresh_existing = table.concat(vim.fn.readfile(test_path), "\n")
              end
              util.notify("asking claude to refine tests against failure")
              runner.collect({
                prompt = prompts.tests_refine(ctx, fresh_existing, output, resolver.framework),
                preset = "tests_refine",
                context_label = test_path .. " (refine)",
              }, function(rout, rerr)
                if rerr then return util.notify(rerr, vim.log.levels.ERROR) end
                if not rout or rout == "" then return util.notify("claude returned no refinement", vim.log.levels.WARN) end
                local rcleaned = util.strip_preamble(rout)
                diff.show({
                  source_path   = test_path,
                  proposed_text = rcleaned,
                  filetype      = ft,
                  title         = "CcTest refine: " .. test_path,
                  on_accept = function()
                    run_tests(resolver, test_path, function(ok2, output2)
                      open_result_float(
                        ok2 and ("CcTest pass — " .. resolver.cmd) or ("CcTest FAIL again — " .. resolver.cmd),
                        output2,
                        nil)
                    end)
                  end,
                })
              end)
            end
          end
          open_result_float(title, output .. (refine and "\n\n_<leader>ar to refine with claude_" or ""), refine)
        end)
      end,
    })
  end)
end

return M
