local M = {}

local config = require("cc-nvim.config")

function M.setup(opts)
  config.setup(opts)
end

function M.toggle(position)
  return require("cc-nvim.terminal").toggle(position)
end

function M.split()
  return require("cc-nvim.terminal").toggle("bottom")
end

function M.float()
  return require("cc-nvim.terminal").toggle("float")
end

local function send_to_claude(text)
  if not text or text == "" then return end
  local terminal = require("cc-nvim.terminal")
  local inject = require("cc-nvim.inject")
  local term = terminal.get()
  if not term or not term:buf_valid() then
    require("cc-nvim.util").notify("could not get claude terminal", vim.log.levels.ERROR)
    return
  end
  if not term:win_valid() then term:show() end
  terminal.with_ready(term, function()
    inject.send(term, text, { submit = config.options.submit_on_send })
  end)
end

function M.send_visual()
  local text = require("cc-nvim.selection").build_block()
  if text then send_to_claude(text) end
end

function M.mention_file()
  local text = require("cc-nvim.mention").current_file()
  if text then send_to_claude(text) end
end

function M.resume()
  return require("cc-nvim.terminal").spawn({ config.options.cmd, "--resume" })
end

function M.pick_session()
  require("cc-nvim.sessions").pick(function(choice)
    require("cc-nvim.terminal").spawn({ config.options.cmd, "--resume", choice.uuid })
  end)
end

local function run_code_preset(key, title)
  local ctx = require("cc-nvim.context").code_context()
  local prompt_fn = require("cc-nvim.prompts")[key]
  local prompt = prompt_fn(ctx)
  require("cc-nvim.float").show({
    title = title,
    prompt = prompt,
    preset = key,
    context_label = ctx.filename .. ":" .. ctx.line_range,
  })
end

function M.explain()      run_code_preset("explain",      "Explain") end
function M.walk_through() run_code_preset("walk_through", "Walk through") end
function M.idiomatic()    run_code_preset("idiomatic",    "Idiomatic") end
function M.critique()     run_code_preset("critique",     "Critique") end
function M.quiz()         run_code_preset("quiz",         "Quiz") end

function M.diag()
  local ctx = require("cc-nvim.context").code_context()
  local diag = require("cc-nvim.context").current_diagnostic()
  if not diag then
    require("cc-nvim.util").notify("no diagnostic in this buffer", vim.log.levels.WARN)
    return
  end
  local prompt = require("cc-nvim.prompts").explain_error(ctx, diag)
  require("cc-nvim.float").show({
    title = "Explain error",
    prompt = prompt,
    preset = "explain_error",
    context_label = ctx.filename .. ":" .. diag.lnum .. " (" .. diag.severity .. ")",
  })
end

function M.diff()
  require("cc-nvim.context").git_diff_uncommitted(function(diff, err)
    if not diff then
      require("cc-nvim.util").notify(err or "no diff", vim.log.levels.WARN)
      return
    end
    local prompt = require("cc-nvim.prompts").explain_diff(diff)
    require("cc-nvim.float").show({
      title = "Explain diff",
      prompt = prompt,
      preset = "explain_diff",
      context_label = "git diff (uncommitted)",
    })
  end)
end

function M.prompt_picker()
  local presets = require("cc-nvim.prompts").presets
  vim.ui.select(presets, {
    prompt = "Claude: which preset?",
    format_item = function(p) return p.label end,
  }, function(choice)
    if not choice then return end
    run_code_preset(choice.key, choice.label)
  end)
end

function M.note()       require("cc-nvim.notes").save_last() end
function M.open_notes() require("cc-nvim.notes").open() end
function M.quiz_me(n)   require("cc-nvim.notes").quiz_me(n) end

function M.commit_msg()
  local git = require("cc-nvim.git")
  local util = require("cc-nvim.util")
  if not git.is_repo() then return util.notify("not a git repo", vim.log.levels.WARN) end
  local diff = git.diff_staged()
  if not diff then return util.notify("no staged changes — `git add` first", vim.log.levels.WARN) end
  local branch = git.branch_current() or "(detached)"
  local subjects = git.log_recent(10)
  local prompt = require("cc-nvim.prompts").commit_msg(diff, subjects, branch)
  require("cc-nvim.float").show({
    title = "Commit message",
    prompt = prompt,
    preset = "commit_msg",
    context_label = "staged diff on " .. branch,
    on_complete = function(response, err)
      if err or not response or response == "" then return end
      local cleaned = require("cc-nvim.util").strip_preamble(response)
      local path, werr = git.write_commit_msg(cleaned)
      if path then
        util.notify("wrote " .. vim.fn.fnamemodify(path, ":~") .. " — `git commit -e` to use")
      else
        util.notify("could not write COMMIT_EDITMSG: " .. (werr or "unknown"), vim.log.levels.ERROR)
      end
    end,
  })
end

function M.review_staged()
  local git = require("cc-nvim.git")
  local util = require("cc-nvim.util")
  if not git.is_repo() then return util.notify("not a git repo", vim.log.levels.WARN) end
  local diff = git.diff_staged()
  if not diff then return util.notify("no staged changes — `git add` first", vim.log.levels.WARN) end
  local prompt = require("cc-nvim.prompts").review_staged(diff)
  require("cc-nvim.float").show({
    title = "Review staged changes",
    prompt = prompt,
    preset = "review_staged",
    context_label = "git diff --cached",
  })
end

local function run_pr_with_base(base)
  local git = require("cc-nvim.git")
  local util = require("cc-nvim.util")
  local diff = git.diff_branch(base)
  if not diff then return util.notify("no diff vs " .. base, vim.log.levels.WARN) end
  local subjects = git.log_branch(base, 30)
  local prompt = require("cc-nvim.prompts").pr_description(base, diff, subjects)
  require("cc-nvim.float").show({
    title = "PR description",
    prompt = prompt,
    preset = "pr_description",
    context_label = "branch vs " .. base,
  })
end

function M.pr_description()
  local git = require("cc-nvim.git")
  local util = require("cc-nvim.util")
  if not git.is_repo() then return util.notify("not a git repo", vim.log.levels.WARN) end
  local base = git.base_branch()
  if base then return run_pr_with_base(base) end
  vim.ui.input({ prompt = "Base branch: ", default = "main" }, function(input)
    if not input or input == "" then return end
    run_pr_with_base(vim.trim(input))
  end)
end

function M.edit(instruction)
  require("cc-nvim.edit").edit(instruction)
end

local function current_qf_diagnostic()
  local qf = vim.fn.getqflist({ idx = 0, items = 0 })
  if not qf or not qf.items or qf.idx == 0 or not qf.items[qf.idx] then return nil end
  local item = qf.items[qf.idx]
  if not item.bufnr or item.bufnr == 0 or not item.lnum or item.lnum == 0 then return nil end
  local bufname = vim.api.nvim_buf_get_name(item.bufnr)
  if bufname == "" then return nil end
  if item.bufnr ~= vim.api.nvim_get_current_buf() then
    vim.cmd("buffer " .. item.bufnr)
  end
  pcall(vim.api.nvim_win_set_cursor, 0, { item.lnum, math.max(0, (item.col or 1) - 1) })
  return {
    severity = ({ E = "ERROR", W = "WARN", I = "INFO", N = "HINT" })[item.type] or "INFO",
    message  = item.text or "(no message)",
    source   = "quickfix",
    lnum     = item.lnum,
    col      = item.col or 1,
  }
end

function M.test()
  require("cc-nvim.test").run()
end

function M.hunk_review()
  require("cc-nvim.hunk").review()
end

function M.tasks()
  require("cc-nvim.tasks").toggle()
end

function M.fix()
  local context_mod = require("cc-nvim.context")
  local diag = context_mod.current_diagnostic() or current_qf_diagnostic()
  if not diag then
    return require("cc-nvim.util").notify("no LSP diagnostic on this line and no quickfix entry", vim.log.levels.WARN)
  end
  local ctx = context_mod.code_context()
  require("cc-nvim.util").notify("asking claude to fix " .. ctx.filename .. ":" .. diag.lnum)
  require("cc-nvim.runner").collect({
    prompt = require("cc-nvim.prompts").fix(ctx, diag),
    preset = "fix",
    context_label = ctx.filename .. ":" .. diag.lnum .. " (" .. diag.severity .. ")",
  }, function(out, err)
    if err then return require("cc-nvim.util").notify(err, vim.log.levels.ERROR) end
    if not out or out == "" then return require("cc-nvim.util").notify("claude returned no patch", vim.log.levels.WARN) end
    local cleaned = require("cc-nvim.util").strip_preamble(out)
    require("cc-nvim.diff").show({
      source_buf    = ctx.source_buf,
      source_range  = { ctx.start_line, ctx.end_line },
      proposed_text = cleaned,
      filetype      = ctx.filetype,
      title         = "CcFix: " .. diag.message:sub(1, 60),
    })
  end)
end

function M.ask(question)
  local function run(q)
    require("cc-nvim.float").show({
      title = "Ask",
      prompt = q,
      preset = "ask",
      context_label = "no code context",
    })
  end
  if question and vim.trim(question) ~= "" then return run(vim.trim(question)) end
  vim.ui.input({ prompt = "Ask claude: " }, function(input)
    if input and vim.trim(input) ~= "" then run(vim.trim(input)) end
  end)
end

local function send_mention_to_pane(text)
  local term = require("cc-nvim.terminal")
  local inject = require("cc-nvim.inject")
  local t = term.get()
  if not t or not t:buf_valid() then
    require("cc-nvim.util").notify("could not get claude terminal", vim.log.levels.ERROR)
    return
  end
  if not t:win_valid() then t:show() end
  term.with_ready(t, function()
    inject.send(t, text, { submit = false })
  end)
end

local function uri_to_relpath(uri)
  local p = vim.uri_to_fname(uri)
  local cwd = vim.fn.getcwd()
  if p:sub(1, #cwd + 1) == cwd .. "/" then return p:sub(#cwd + 2) end
  return vim.fn.fnamemodify(p, ":~")
end

function M.mention_symbol()
  local clients = vim.lsp.get_clients({ bufnr = 0 })
  if #clients == 0 then
    require("cc-nvim.util").notify("no LSP attached", vim.log.levels.WARN)
    return
  end
  local enc = clients[1].offset_encoding or "utf-16"
  local params = vim.lsp.util.make_position_params(0, enc)
  vim.lsp.buf_request_all(0, "textDocument/definition", params, function(results)
    local locations = {}
    for _, r in pairs(results) do
      if r.result then
        local res = r.result
        if res.uri or res.targetUri then res = { res } end
        for _, loc in ipairs(res) do table.insert(locations, loc) end
      end
    end
    if #locations == 0 then
      vim.schedule(function()
        require("cc-nvim.util").notify("no definition found for symbol under cursor", vim.log.levels.WARN)
      end)
      return
    end
    local function use(loc)
      local uri = loc.uri or loc.targetUri
      local range = loc.range or loc.targetSelectionRange or loc.targetRange
      local line = (range and range.start and range.start.line or 0) + 1
      local mention = "@" .. uri_to_relpath(uri) .. ":" .. line .. " "
      vim.schedule(function() send_mention_to_pane(mention) end)
    end
    if #locations == 1 then return use(locations[1]) end
    local items = {}
    for _, loc in ipairs(locations) do
      local uri = loc.uri or loc.targetUri
      local range = loc.range or loc.targetSelectionRange or loc.targetRange
      local line = (range and range.start and range.start.line or 0) + 1
      table.insert(items, { loc = loc, label = uri_to_relpath(uri) .. ":" .. line })
    end
    vim.schedule(function()
      vim.ui.select(items, {
        prompt = "Definition",
        format_item = function(i) return i.label end,
      }, function(choice)
        if choice then use(choice.loc) end
      end)
    end)
  end)
end

local function list_candidate_files()
  local seen, items = {}, {}
  local cwd = vim.fn.getcwd()
  local function add(path)
    if path == "" or seen[path] then return end
    seen[path] = true
    table.insert(items, path)
  end
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(b) and vim.bo[b].buflisted then
      local name = vim.api.nvim_buf_get_name(b)
      if name ~= "" and vim.fn.filereadable(name) == 1 then
        local rel = name
        if name:sub(1, #cwd + 1) == cwd .. "/" then rel = name:sub(#cwd + 2) end
        add(rel)
      end
    end
  end
  local res = vim.system({ "git", "ls-files" }, { cwd = cwd, text = true }):wait()
  if res.code == 0 and res.stdout then
    for line in (res.stdout .. "\n"):gmatch("([^\n]+)\n") do add(line) end
  end
  return items
end

function M.mention_files()
  local all = list_candidate_files()
  if #all == 0 then
    require("cc-nvim.util").notify("no files to pick from", vim.log.levels.WARN)
    return
  end
  local selected = {}
  local function pick()
    local items = { "✓ Done — insert " .. #selected .. " file" .. (#selected == 1 and "" or "s") }
    for _, f in ipairs(all) do
      if not selected[f] then table.insert(items, f) end
    end
    vim.ui.select(items, {
      prompt = "Add file mention (Esc to cancel)",
    }, function(choice, idx)
      if not choice then return end
      if idx == 1 then
        if vim.tbl_count(selected) == 0 then return end
        local parts = {}
        for f, _ in pairs(selected) do table.insert(parts, "@" .. f) end
        table.sort(parts)
        send_mention_to_pane(table.concat(parts, " ") .. " ")
        return
      end
      selected[choice] = true
      pick()
    end)
  end
  pick()
end

return M
