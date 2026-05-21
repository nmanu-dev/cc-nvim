local config = require("cc-nvim.config")

local M = {}

local function truncate(text, max_kb)
  local max = max_kb * 1024
  if #text <= max then return text end
  return text:sub(1, max) .. "\n\n… [truncated]"
end

local function git(args)
  local res = vim.system({ "git", unpack(args) }, { cwd = vim.fn.getcwd(), text = true }):wait()
  if res.code ~= 0 then return nil, res.stderr or "" end
  return res.stdout or "", nil
end

function M.is_repo()
  local out = git({ "rev-parse", "--is-inside-work-tree" })
  return out and vim.trim(out) == "true"
end

function M.diff_staged()
  local out = git({ "diff", "--cached" })
  if not out or out == "" then return nil end
  return truncate(out, config.options.learn.max_diff_kb)
end

function M.diff_branch(base)
  local out = git({ "diff", base .. "...HEAD" })
  if not out or out == "" then return nil end
  return truncate(out, config.options.learn.max_diff_kb)
end

function M.log_recent(n)
  local out = git({ "log", "-n", tostring(n or 10), "--pretty=format:%s" })
  if not out or out == "" then return {} end
  return vim.split(vim.trim(out), "\n", { plain = true })
end

function M.log_branch(base, n)
  local out = git({ "log", base .. "..HEAD", "-n", tostring(n or 30), "--pretty=format:%s" })
  if not out or out == "" then return {} end
  return vim.split(vim.trim(out), "\n", { plain = true })
end

function M.branch_current()
  local out = git({ "branch", "--show-current" })
  if not out then return nil end
  local trimmed = vim.trim(out)
  return trimmed ~= "" and trimmed or nil
end

function M.base_branch()
  local out = git({ "symbolic-ref", "refs/remotes/origin/HEAD", "--short" })
  if out and vim.trim(out) ~= "" then
    return (vim.trim(out):gsub("^origin/", ""))
  end
  for _, name in ipairs({ "main", "master", "develop" }) do
    local exists = git({ "rev-parse", "--verify", name })
    if exists then return name end
  end
  return nil
end

function M.commit_editmsg_path()
  local out = git({ "rev-parse", "--git-path", "COMMIT_EDITMSG" })
  if not out then return nil end
  local rel = vim.trim(out)
  if rel:sub(1, 1) ~= "/" then rel = vim.fn.getcwd() .. "/" .. rel end
  return rel
end

function M.diff_staged_raw()
  return git({ "diff", "--cached", "--no-color", "--unified=3" })
end

function M.apply_patch(patch_text, opts)
  opts = opts or {}
  local tmp = vim.fn.tempname() .. ".patch"
  local fh = io.open(tmp, "w")
  if not fh then return nil, "could not write temp patch file" end
  fh:write(patch_text)
  if not patch_text:match("\n$") then fh:write("\n") end
  fh:close()
  local args = { "apply" }
  if opts.cached  then table.insert(args, "--cached") end
  if opts.reverse then table.insert(args, "-R") end
  table.insert(args, tmp)
  local out, err = git(args)
  pcall(os.remove, tmp)
  if out == nil then return nil, err end
  return true
end

function M.add(file)
  return git({ "add", "--", file })
end

function M.write_commit_msg(text)
  local path = M.commit_editmsg_path()
  if not path then return nil, "could not resolve COMMIT_EDITMSG path" end
  local fh = io.open(path, "w")
  if not fh then return nil, "could not open " .. path end
  fh:write(text)
  if not text:match("\n$") then fh:write("\n") end
  fh:close()
  return path
end

return M
