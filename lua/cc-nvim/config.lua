local M = {}

M.defaults = {
  cmd = "claude",
  position = "right",
  float = { width = 0.85, height = 0.85, border = "rounded" },
  right = { width = 0.4 },
  bottom = { height = 0.4 },
  submit_on_send = false,
  ready_delay_ms = 120,
  env = { TERM = "xterm-256color" },
  learn = {
    float = { width = 0.6, height = 0.8, border = "rounded" },
    inherit_chat = true,
    timeout_ms = 60000,
    max_output_kb = 256,
    max_code_kb = 16,
    max_diff_kb = 8,
  },
  notes = {
    path = ".cc-nvim/notes.md",
  },
  test = {
    -- filetype -> { test_path = fn(src_relpath) -> test_relpath, framework, cmd }
    resolvers = {
      rust = {
        test_path = function(p) return p end,
        framework = "rust #[cfg(test)] mod tests",
        cmd       = "cargo test",
      },
      go = {
        test_path = function(p) return (p:gsub("%.go$", "_test.go")) end,
        framework = "Go testing package",
        cmd       = "go test ./...",
      },
      python = {
        test_path = function(p)
          return (p:gsub("([^/]+)%.py$", "tests/test_%1.py"))
        end,
        framework = "pytest",
        cmd       = "pytest -q",
      },
      javascript = {
        test_path = function(p) return (p:gsub("%.js$", ".test.js")) end,
        framework = "vitest or jest",
        cmd       = "npm test --silent",
      },
      typescript = {
        test_path = function(p) return (p:gsub("%.tsx?$", ".test.ts")) end,
        framework = "vitest or jest",
        cmd       = "npm test --silent",
      },
      lua = {
        test_path = function(p)
          local out, n = p:gsub("^lua/(.+)%.lua$", "tests/%1_spec.lua")
          if n == 0 then out = p:gsub("%.lua$", "_spec.lua") end
          return out
        end,
        framework = "busted (plenary-compatible)",
        cmd       = "busted",
      },
    },
  },
}

M.options = vim.deepcopy(M.defaults)

function M.setup(opts)
  M.options = vim.tbl_deep_extend("force", M.defaults, opts or {})
end

return M
