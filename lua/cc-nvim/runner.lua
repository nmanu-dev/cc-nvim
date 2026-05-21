local config = require("cc-nvim.config")

local M = {}

M._last = nil

local function build_argv(opts)
  local argv = {
    config.options.cmd, "-p", opts.prompt,
    "--output-format", "stream-json",
    "--verbose",
    "--include-partial-messages",
  }
  if config.options.learn.inherit_chat and opts.inherit_chat ~= false then
    table.insert(argv, "--continue")
    table.insert(argv, "--fork-session")
  end
  return argv
end

local RENDER_THROTTLE_NS = 33 * 1e6  -- ~30 fps

local function maybe_render(state, callbacks, force)
  if not state.dirty then return end
  local now = vim.uv.hrtime()
  if not force and (now - state.last_render_ns) < RENDER_THROTTLE_NS then return end
  state.last_render_ns = now
  state.cached_text = table.concat(state.chunks)
  state.dirty = false
  if callbacks.on_delta then callbacks.on_delta(state.cached_text, state.cached_text) end
end

local function handle_event(state, msg, callbacks)
  if type(msg) ~= "table" then return end
  if msg.type == "stream_event" and msg.event then
    local ev = msg.event
    if ev.type == "content_block_delta" and ev.delta and ev.delta.type == "text_delta"
        and type(ev.delta.text) == "string" then
      table.insert(state.chunks, ev.delta.text)
      state.dirty = true
      maybe_render(state, callbacks, false)
    end
  elseif msg.type == "assistant" and msg.message and type(msg.message.content) == "table" then
    -- fallback: if we never saw deltas, take the final text from the assistant message
    if #state.chunks == 0 then
      for _, block in ipairs(msg.message.content) do
        if block.type == "text" and type(block.text) == "string" then
          table.insert(state.chunks, block.text)
        end
      end
      if #state.chunks > 0 then
        state.dirty = true
        maybe_render(state, callbacks, true)
      end
    end
  elseif msg.type == "result" then
    state.result = msg
    if msg.is_error and type(msg.result) == "string" and #state.chunks == 0 then
      table.insert(state.chunks, msg.result)
      state.dirty = true
    end
  end
end

function M.run(opts, callbacks)
  callbacks = callbacks or {}
  local argv = build_argv(opts)
  local started = vim.uv.hrtime()
  local task_id = opts.task_id
  local tasks_mod
  if task_id then
    -- lazy require to avoid a require cycle: tasks.retry -> runner.run -> tasks
    tasks_mod = require("cc-nvim.tasks")
  end
  local state = {
    chunks = {},
    cached_text = "",
    dirty = false,
    last_render_ns = 0,
    result = nil,
    stdout_buf = "",
    stderr_buf = "",
  }
  local max_bytes = config.options.learn.max_output_kb * 1024

  local function process_line(line)
    if line == "" then return end
    local ok, msg = pcall(vim.json.decode, line)
    if ok then handle_event(state, msg, callbacks) end
  end

  local function drain(buf, eof)
    local cur = buf
    while true do
      local nl = cur:find("\n", 1, true)
      if not nl then break end
      local line = cur:sub(1, nl - 1)
      cur = cur:sub(nl + 1)
      process_line(line)
    end
    if eof and cur ~= "" then
      process_line(cur)
      cur = ""
    end
    return cur
  end

  local wrapped_on_delta = callbacks.on_delta
  callbacks.on_delta = function(delta, accumulated)
    if tasks_mod then tasks_mod.append(task_id, accumulated) end
    if wrapped_on_delta then wrapped_on_delta(delta, accumulated) end
  end

  local job = vim.fn.jobstart(argv, {
    cwd = vim.fn.getcwd(),
    on_stdout = function(_, data)
      if not data then return end
      state.stdout_buf = state.stdout_buf .. table.concat(data, "\n")
      state.stdout_buf = drain(state.stdout_buf, false)
    end,
    on_stderr = function(_, data)
      if data then state.stderr_buf = state.stderr_buf .. table.concat(data, "\n") end
    end,
    on_exit = function(_, code)
      state.stdout_buf = drain(state.stdout_buf, true)
      vim.schedule(function()
        maybe_render(state, callbacks, true)  -- flush any tail chunks
        local elapsed_ms = math.floor((vim.uv.hrtime() - started) / 1e6)
        local out = state.cached_text
        if out == "" and #state.chunks > 0 then out = table.concat(state.chunks) end
        local err
        if code ~= 0 then
          err = "claude -p exited with code " .. code
          if state.stderr_buf ~= "" then err = err .. "\n" .. state.stderr_buf end
        elseif state.result and state.result.is_error then
          err = state.result.result or "claude reported is_error=true"
        end
        if #out > max_bytes then
          out = out:sub(1, max_bytes) .. "\n\n… [truncated]"
        end
        if not err then
          M._last = {
            prompt = opts.prompt,
            response = out,
            preset = opts.preset,
            context_label = opts.context_label,
            ts = os.time(),
            cost_usd = state.result and state.result.total_cost_usd,
            duration_ms = state.result and state.result.duration_ms or elapsed_ms,
          }
        end
        if tasks_mod then tasks_mod.finish(task_id, out, err) end
        if callbacks.on_done then callbacks.on_done(out, err, elapsed_ms) end
      end)
    end,
  })

  if tasks_mod then tasks_mod.set_job_id(task_id, job) end

  if job <= 0 then
    if tasks_mod then tasks_mod.finish(task_id, nil, "failed to spawn claude") end
    vim.schedule(function()
      if callbacks.on_done then callbacks.on_done(nil, "failed to spawn claude", 0) end
    end)
  end

  return job
end

function M.last() return M._last end

-- Convenience wrapper: run a headless prompt and get the full response in a
-- single callback, no streaming render. Used by features that feed the
-- response into a diff-preview (edit/fix/test/hunk-revise).
function M.collect(opts, on_complete)
  return M.run(opts, {
    on_done = function(out, err, elapsed_ms)
      if on_complete then on_complete(out, err, elapsed_ms) end
    end,
  })
end

return M
