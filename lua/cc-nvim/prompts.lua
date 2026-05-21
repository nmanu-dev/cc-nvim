local M = {}

local function code_block(ctx)
  return ("%s:%s\n```%s\n%s\n```"):format(ctx.filename, ctx.line_range, ctx.filetype, ctx.code)
end

function M.explain(ctx)
  return ([[
Explain this %s code. First give a 1-2 sentence high-level summary of what it does
and why it exists. Then walk through the important lines. Assume I know %s the
language but not this codebase. Be concrete — name the patterns or library
features in play.

%s
]]):format(ctx.filetype, ctx.filetype, code_block(ctx))
end

function M.walk_through(ctx)
  return ([[
Walk through this %s code line by line, tutorial-style, as if teaching a junior
engineer. For each meaningful step, say what it does AND why it's written that
way. Skip trivial lines. End with one "concept to take away".

%s
]]):format(ctx.filetype, code_block(ctx))
end

function M.idiomatic(ctx)
  return ([[
Suggest a more idiomatic %s version of this code. For each change you propose,
name the pattern, principle, or library feature you're applying, and explain
*why* it's more idiomatic. Goal: I should be able to apply the pattern myself
next time without your help.

%s
]]):format(ctx.filetype, code_block(ctx))
end

function M.critique(ctx)
  return ([[
Critique this %s code as a senior reviewer. Do NOT rewrite it. Call out specific
patterns, anti-patterns, or trade-offs, and explain the lesson behind each one.
Be honest — if it's mostly fine, say so and pick the single most interesting
thing to comment on.

%s
]]):format(ctx.filetype, code_block(ctx))
end

function M.explain_error(ctx, diag)
  return ([[
I'm getting this %s diagnostic from %s at line %d:

> [%s] %s

Here's the surrounding code:

%s

Don't just fix it. Explain:
1. What this error actually means.
2. Why it's happening *here* specifically.
3. The underlying concept I should learn so I avoid this class of error next time.

Only at the end, briefly state the fix.
]]):format(ctx.filetype, diag.source, diag.lnum, diag.severity, diag.message, code_block(ctx))
end

function M.explain_diff(diff_text)
  return ([[
Walk me through these changes from `git diff` as a senior reviewer would. For
each meaningful hunk: what I changed, what behavior it changes, and why this
piece works (or doesn't). End with one "thing to remember" about this kind of
change.

```diff
%s
```
]]):format(diff_text)
end

function M.quiz(ctx)
  return ([[
Without showing me answers first, ask me 3 questions about this %s code that
test whether I really understand it (not trivia — conceptual). Wait for my
answers before grading. After I respond, grade each answer and explain anything
I missed.

%s
]]):format(ctx.filetype, code_block(ctx))
end

M.presets = {
  { key = "explain",       label = "Explain (high-level + key lines)",     fn = M.explain },
  { key = "walk_through",  label = "Walk through (tutorial, line by line)", fn = M.walk_through },
  { key = "idiomatic",     label = "Idiomatic (name the patterns)",        fn = M.idiomatic },
  { key = "critique",      label = "Critique (no rewrite)",                 fn = M.critique },
  { key = "quiz",          label = "Quiz me on this code",                  fn = M.quiz },
}

local function bullet_list(items)
  if not items or #items == 0 then return "" end
  local out = {}
  for _, item in ipairs(items) do table.insert(out, "- " .. item) end
  return table.concat(out, "\n")
end

function M.commit_msg(diff, recent_subjects, branch)
  local examples = ""
  if recent_subjects and #recent_subjects > 0 then
    examples = "\n\nRecent commit subjects from this repo — match the style:\n" .. bullet_list(recent_subjects)
  end
  return ([[
Write a git commit message for these staged changes on branch `%s`.

Output ONLY the commit message itself — no preamble, no explanation, no
surrounding quotes or code fences. Subject line in imperative mood, ≤72
chars. If a body is warranted, add a blank line then a short paragraph
explaining *why* (not what — the diff already shows what).%s

```diff
%s
```
]]):format(branch or "(detached)", examples, diff)
end

function M.review_staged(diff)
  return ([[
Review these staged changes as a senior reviewer. Be brief — list specific
issues, not approval. For each issue: cite file and line range, name what's
wrong, and give a one-line fix suggestion. If the diff is clean, say
"Looks good to merge" and stop. Skip style nits unless they actually matter.

Focus on: bugs, missing edge cases, missing tests, security smells, naming
mistakes.

```diff
%s
```
]]):format(diff)
end

function M.pr_description(base, diff, branch_subjects)
  local commits = ""
  if branch_subjects and #branch_subjects > 0 then
    commits = "\n\nCommits in this branch:\n" .. bullet_list(branch_subjects)
  end
  return ([[
Generate a pull request description for this branch (base: `%s`). Output ONLY
the description body in this exact format, with no extra preamble or trailing
commentary:

## Summary
- <one bullet per logical change; focus on why and user impact; <80 chars>

## Test plan
- [ ] <verifiable step a reviewer can take>
- [ ] <…>

Be concise. Skip trivial details (formatting, renames, lint fixes) unless
they're the point of the PR.%s

```diff
%s
```
]]):format(base, commits, diff)
end

function M.edit(ctx, instruction)
  return ([[
You are editing a block of %s code. Apply this change: %s

Current code from %s:%s:

```%s
%s
```

Output ONLY the replacement block — exactly the lines that should replace the
current code. No preamble, no explanation, no surrounding fences, no commentary
about your reasoning. Preserve the leading indentation of the original block so
the result drops in cleanly.
]]):format(ctx.filetype, instruction, ctx.filename, ctx.line_range, ctx.filetype, ctx.code)
end

function M.fix(ctx, diag)
  return ([[
You are fixing a %s diagnostic.

Diagnostic from %s at line %d:
> [%s] %s

Surrounding code (%s:%s):

```%s
%s
```

Output ONLY the corrected replacement block — exactly the lines that should
replace the current code. No preamble, no explanation, no fences. Preserve
indentation. Make the minimal change required to fix the diagnostic.
]]):format(ctx.filetype, diag.source, diag.lnum, diag.severity, diag.message,
           ctx.filename, ctx.line_range, ctx.filetype, ctx.code)
end

function M.tests(ctx, existing_test_text, framework_hint)
  local existing_block = ""
  if existing_test_text and existing_test_text ~= "" then
    existing_block = ("\n\nExisting test file contents:\n\n```%s\n%s\n```\n\nAppend new tests — do NOT remove or rewrite existing ones."):format(
      ctx.filetype, existing_test_text)
  end
  return ([[
Generate tests for this %s code using %s.

```%s
%s
```

Code is from %s:%s.%s

Output ONLY the full contents of the test file (after your additions) — no
preamble, no explanation, no surrounding fences. The output must be a valid,
ready-to-write file. Cover the obvious happy path and at least one edge case.
]]):format(ctx.filetype, framework_hint or "the project's test framework",
           ctx.filetype, ctx.code, ctx.filename, ctx.line_range, existing_block)
end

function M.tests_refine(ctx, test_file_text, failure_output, framework_hint)
  return ([[
The tests below are failing. Revise them so they pass against the
implementation, using %s.

Implementation (%s:%s):

```%s
%s
```

Current test file:

```%s
%s
```

Test runner output (failure):

```
%s
```

Output ONLY the corrected full contents of the test file — no preamble, no
fences, no commentary. Keep passing tests intact; only fix what's broken.
]]):format(framework_hint or "the project's test framework",
           ctx.filename, ctx.line_range, ctx.filetype, ctx.code,
           ctx.filetype, test_file_text, failure_output)
end

function M.hunk_review(file, hunk_text)
  return ([[
Briefly review this hunk from `%s`. 2-4 sentences. No rewrite. Call out the
single most important thing: a bug, missing edge case, naming issue, or "looks
good" — whichever is true. Skip style nits.

```diff
%s
```
]]):format(file, hunk_text)
end

function M.hunk_revise(file, file_contents, hunk_text, instruction)
  return ([[
You are revising one specific hunk inside `%s`. The change to make: %s

Full current file contents:

```
%s
```

The hunk under discussion (unified diff):

```diff
%s
```

Output ONLY the full new contents of the file after your revision — no
preamble, no explanation, no fences. Only modify what's needed to satisfy the
instruction; leave the rest of the file untouched.
]]):format(file, instruction, file_contents, hunk_text)
end

return M
