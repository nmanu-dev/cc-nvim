if vim.g.loaded_cc_nvim then return end
vim.g.loaded_cc_nvim = 1

local function cmd(name, fn, opts)
  vim.api.nvim_create_user_command(name, fn, opts or {})
end

cmd("CcToggle",   function() require("cc-nvim").toggle() end,        { desc = "Toggle Claude pane" })
cmd("CcSplit",    function() require("cc-nvim").split() end,         { desc = "Toggle Claude in a bottom split" })
cmd("CcFloat",    function() require("cc-nvim").float() end,         { desc = "Toggle Claude in a float" })
cmd("CcSend",     function() require("cc-nvim").send_visual() end,   { desc = "Send visual selection to Claude", range = true })
cmd("CcMention",  function() require("cc-nvim").mention_file() end,  { desc = "Insert @current-file into Claude" })
cmd("CcResume",   function() require("cc-nvim").resume() end,        { desc = "claude --resume (interactive picker)" })
cmd("CcSessions", function() require("cc-nvim").pick_session() end,  { desc = "Pick a session and resume" })

cmd("CcExplain",   function() require("cc-nvim").explain() end,       { desc = "Explain code (selection or enclosing fn)", range = true })
cmd("CcWalk",      function() require("cc-nvim").walk_through() end,  { desc = "Tutorial walkthrough", range = true })
cmd("CcIdiomatic", function() require("cc-nvim").idiomatic() end,     { desc = "Idiomatic suggestions", range = true })
cmd("CcCritique",  function() require("cc-nvim").critique() end,      { desc = "Senior-review critique", range = true })
cmd("CcDiag",      function() require("cc-nvim").diag() end,          { desc = "Explain current LSP diagnostic" })
cmd("CcDiff",      function() require("cc-nvim").diff() end,          { desc = "Explain `git diff`" })
cmd("CcQuiz",      function() require("cc-nvim").quiz() end,          { desc = "Quiz me on this code", range = true })
cmd("CcPrompt",    function() require("cc-nvim").prompt_picker() end, { desc = "Pick a learning preset" })
cmd("CcNote",      function() require("cc-nvim").note() end,          { desc = "Save last response as a note" })
cmd("CcNotes",     function() require("cc-nvim").open_notes() end,    { desc = "Open the notes file" })
cmd("CcQuizMe",    function(o) require("cc-nvim").quiz_me(tonumber(o.args) or 3) end,
                                                                       { desc = "Quiz from saved notes (in pane)", nargs = "?" })

cmd("CcCommit",    function() require("cc-nvim").commit_msg() end,     { desc = "Generate commit message from staged diff" })
cmd("CcReview",    function() require("cc-nvim").review_staged() end,  { desc = "Review staged changes" })
cmd("CcPR",        function() require("cc-nvim").pr_description() end, { desc = "Generate PR description from branch diff" })

cmd("CcAsk",           function(o) require("cc-nvim").ask(o.args ~= "" and o.args or nil) end,
                                                                       { desc = "Ask claude (no code context)", nargs = "?" })
cmd("CcEdit",          function(o) require("cc-nvim").edit(o.args ~= "" and o.args or nil) end,
                                                                       { desc = "AI edit at cursor (diff preview)", range = true, nargs = "?" })
cmd("CcFix",           function() require("cc-nvim").fix() end,        { desc = "Patch current diagnostic or quickfix entry (diff preview)" })
cmd("CcTest",          function() require("cc-nvim").test() end,       { desc = "Generate (and run) tests for the function under cursor" })
cmd("CcHunk",          function() require("cc-nvim").hunk_review() end, { desc = "Per-hunk review/revert/revise over staged diff" })
cmd("CcTasks",         function() require("cc-nvim").tasks() end,       { desc = "Toggle the background tasks panel" })
cmd("CcMentionSymbol", function() require("cc-nvim").mention_symbol() end, { desc = "Insert @<symbol-definition-file:line> into pane" })
cmd("CcMentionFiles",  function() require("cc-nvim").mention_files() end,  { desc = "Pick multiple files to @-mention in pane" })
