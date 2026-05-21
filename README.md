# cc-nvim

A small Neovim plugin that hosts the real `claude` CLI inside a Snacks terminal so you can use Claude Code without leaving Neovim/tmux.

## What it does

- **TUI passthrough.** Runs the actual `claude` binary inside `:terminal`. Every claude feature (slash commands, plan mode, MCP, hooks, model picker) works unchanged.
- **One claude per cwd.** Snacks.terminal keys by `{cmd, cwd, count=1}` so toggling the pane reuses the same session.
- **Editor-aware injection.** Send a visual selection as a fenced block with `path:line-range` header; insert `@<current-file>` at a keypress. Text is written via `nvim_chan_send` wrapped in bracketed-paste so multi-line payloads don't submit prematurely.
- **Sessions.** `:CcResume` opens claude's own picker. `:CcSessions` lists `~/.claude/projects/<mangled-cwd>/*.jsonl` (mtime-sorted, labelled with the first user message) and resumes via `claude --resume <uuid>`.

## Requirements

- Neovim 0.10+ (uses `vim.json`, `vim.ui.select`, `nvim_chan_send`).
- [`folke/snacks.nvim`](https://github.com/folke/snacks.nvim) with the `terminal` module available (`opts.terminal` does not need to be enabled — `Snacks.terminal` is always loaded).
- `claude` on `$PATH` (Claude Code 2.x).

## Install (lazy.nvim, local dev)

```lua
return {
  "cc-nvim",
  dir = "/path/to/cc-nvim",
  dev = true,
  lazy = true,
  dependencies = { "folke/snacks.nvim" },
  cmd = { "CcToggle", "CcSplit", "CcResume", "CcSessions", "CcSend", "CcMention" },
  keys = {
    { "<leader>aa", function() require("cc-nvim").toggle() end,       desc = "Claude: toggle" },
    { "<leader>aA", function() require("cc-nvim").split() end,        desc = "Claude: toggle split" },
    { "<leader>as", function() require("cc-nvim").send_visual() end,  mode = "x", desc = "Claude: send selection" },
    { "<leader>am", function() require("cc-nvim").mention_file() end, desc = "Claude: @file" },
    { "<leader>ar", function() require("cc-nvim").resume() end,       desc = "Claude: --resume" },
    { "<leader>al", function() require("cc-nvim").pick_session() end, desc = "Claude: sessions" },
  },
  opts = {},
  config = function(_, opts) require("cc-nvim").setup(opts) end,
}
```

## Configuration

Defaults:

```lua
require("cc-nvim").setup({
  cmd = "claude",
  position = "float",                                    -- "float" | "bottom" | "right" | ...
  float = { width = 0.85, height = 0.85, border = "rounded" },
  split = { position = "bottom", height = 0.4 },
  submit_on_send = false,                                -- never auto-submit in v1
  ready_delay_ms = 120,                                  -- defer first send so claude's render finishes
  env = { TERM = "xterm-256color" },
})
```

## Commands

### Chat pane (V1)

| Command       | What it does                                              |
|---------------|-----------------------------------------------------------|
| `:CcToggle`   | Show/hide the claude pane (right split).                  |
| `:CcSplit`    | Show/hide the claude pane in a bottom split.              |
| `:CcFloat`    | Show/hide the claude pane as a float.                     |
| `:CcSend`     | Visual mode: send selection as a fenced block.            |
| `:CcMention`  | Insert `@<current-file>` into claude's prompt.            |
| `:CcResume`   | Spawn `claude --resume` (claude shows its own picker).    |
| `:CcSessions` | Pick from prior sessions for this cwd and resume.         |

### Learning presets (V2) — open in a markdown float

| Command         | Keymap         | Prompt frame |
|-----------------|----------------|--------------|
| `:CcExplain`    | `<leader>ae`   | High-level + key-line explanation. |
| `:CcWalk`       | `<leader>aw`   | Line-by-line tutorial walkthrough. |
| `:CcIdiomatic`  | `<leader>ai`   | Idiomatic suggestions; names the patterns. |
| `:CcCritique`   | `<leader>ac`   | Senior-review critique, no rewrite. |
| `:CcDiag`       | `<leader>ad`   | Explains the LSP diagnostic on the current line as a concept, not a fix. |
| `:CcDiff`       | `<leader>aD`   | Walks through your uncommitted `git diff`. |
| `:CcQuiz`       | `<leader>aq`   | Generates 3 conceptual questions about the code. |
| `:CcPrompt`     | `<leader>ap`   | Picker over all presets. |

Float keymaps: `q` close, `<C-y>` yank response, `<C-n>` save as note, `<C-c>` send the same prompt into the chat pane for follow-up.

Code context: if you have a visual selection, it's used. Otherwise the plugin uses treesitter to find the enclosing function/method/class. Falls back to cursor ± 20 lines if treesitter isn't available.

By default, headless preset calls use `--continue --fork-session`, which inherits the cwd's most recent chat context but does NOT pollute it. Set `learn.inherit_chat = false` to disable.

### Notes & retention (V2)

| Command       | Keymap         | What it does |
|---------------|----------------|--------------|
| `:CcNote`     | `<leader>an`   | Save the last float response into `<cwd>/.cc-nvim/notes.md`. |
| `:CcNotes`    | `<leader>aN`   | Open the notes file. |
| `:CcQuizMe`   | `<leader>aQ`   | Pull the 3 most-recent notes and quiz me in the chat pane. |

### Git workflow (V3)

| Command       | Keymap         | What it does |
|---------------|----------------|--------------|
| `:CcCommit`   | `<leader>agc`  | Commit message from staged diff; also writes to `.git/COMMIT_EDITMSG`. |
| `:CcReview`   | `<leader>agr`  | Reviewer-style critique of staged changes. |
| `:CcPR`       | `<leader>agp`  | PR description (Summary + Test plan) from branch vs base diff. |

### Iteration & mention helpers (V4)

| Command            | Keymap         | What it does |
|--------------------|----------------|--------------|
| `:CcAsk`           | `<leader>a?`   | One-shot question to the float — no code context required. |
| `:CcMentionSymbol` | `<leader>aS`   | Insert `@<defining-file>:<line>` for the symbol under the cursor via LSP. |
| `:CcMentionFiles`  | `<leader>aM`   | Pick multiple files (looped `vim.ui.select`) and insert as `@<path>` mentions. |
| (float keymap)     | `<C-r>`        | Refine the last response: input an "also…" instruction, prepend to the original prompt, rerun. |

### Write-back features (V5)

These commands ask claude for a concrete code change, then route the response through a side-by-side diff preview before anything touches your buffer or working tree.

| Command       | Suggested keymap | What it does |
|---------------|------------------|--------------|
| `:CcEdit`     | `<leader>ax`     | Prompt for an edit instruction; claude returns a replacement for the enclosing function (or visual selection); review hunk-by-hunk and accept/reject. |
| `:CcFix`      | `<leader>af`     | Take the LSP diagnostic on the current line (or current `:cnext` quickfix entry) + enclosing function; claude returns a patch; review in diff preview. |
| `:CcTest`     | `<leader>at`     | Resolve a test file path by filetype convention, generate tests for the function under cursor, diff-preview against the existing test file. On accept, runs the configured `test_cmd`. On failure, offers `<leader>ar` to refine. |
| `:CcHunk`     | `<leader>agh`    | Walk `git diff --cached` one hunk at a time. Each hunk gets a short claude review and these keymaps: `]h`/`[h` next/prev, `a` accept, `r` revert (`git apply --cached -R`), `e` revise with claude. |
| `:CcTasks`    | `<leader>aT`     | Toggle a bottom-split panel listing in-flight and completed headless claude tasks. Every `:CcExplain`/`:CcReview`/etc. is auto-registered. Keymaps: `<CR>` peek streaming output, `d` discard (kills running job), `r` retry, `q` close. |

**Diff-preview buffer-local keymaps** (active when `:CcEdit` / `:CcFix` / `:CcTest` / `:CcHunk` opens the diff view):

| Keymap         | What it does |
|----------------|--------------|
| `<leader>aA`   | Accept all — write the proposed buffer back to the source. |
| `<leader>aR`   | Reject all — close, leave source untouched. |
| `<leader>ah`   | Accept the hunk under cursor (proposed pane). |
| `<leader>ar`   | Reject the hunk under cursor — `:diffget` from original. |
| `q`            | Close (reject). |

Vim's native `]c` / `[c` navigation and `do` / `dp` per-hunk operations also work inside the diff view.

#### `:CcTest` configuration

Default per-filetype resolvers live in `config.test.resolvers` (`rust`, `go`, `python`, `javascript`, `typescript`, `lua`). Each is `{ test_path = fn(src) -> test, framework = "...", cmd = "..." }`. Override per-project:

```lua
require("cc-nvim").setup({
  test = {
    resolvers = {
      python = { test_path = function(p) return p:gsub("([^/]+)%.py$", "tests/test_%1.py") end,
                 framework = "pytest", cmd = "uv run pytest -q" },
    },
  },
})
```

## Notes

- **`q` hides the pane.** Snacks' terminal binds `q` in terminal-normal mode to `:hide`. Use `<leader>aa` or `:CcToggle` to bring it back.
- **`<C-w>` passthrough.** From inside the claude terminal, `<C-w>h/j/k/l/w/q` etc. work normally — buffer-local tnoremap that escapes to terminal-normal first.
- **Resume replaces the persistent session.** Because `count=1` is reused, `:CcResume` / `:CcSessions` take over the per-cwd slot. To keep both, change `count` (not exposed in v1 config).
- **Bracketed paste required.** If `claude` ever drops bracketed-paste support, multi-line `:CcSend` payloads will line-ghost or submit early. Fix is to fall back to per-line `chansend` with `\r` between lines.
- **Each learning preset is a billable `claude -p` call.** Cold-start ~3-7 s; responses then stream live into the float (no more blocking wait). Uses `--output-format stream-json --verbose --include-partial-messages`.
- **Fork-session isolation.** With `learn.inherit_chat = true` (default), each preset runs with `--continue --fork-session` so it inherits your live chat's working context but does NOT modify it. Each call creates a new jsonl in `~/.claude/projects/<mangled-cwd>/`; they're harmless but will appear in `:CcSessions`.
- **Add `.cc-nvim/` to your global `.gitignore`** if you don't want per-project notes checked in.
