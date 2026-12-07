-- mod-version:3
-- terminal.lua - open a terminal in the folder of the current file.
--
-- Trigger the "terminal:open" command (bound to f12 by default, and available
-- in the command palette) to launch the user's terminal emulator with its
-- working directory set to the folder of the file being edited. With no file
-- open it falls back to the project directory.
--
-- Lite XL has no built-in terminal view, so this spawns an external terminal
-- emulator. The default terminal is auto-detected: $TERMINAL, then
-- xdg-terminal-exec, then the Xfce "TerminalEmulator" helper, then the first
-- known emulator found on PATH. Override it with config.plugins.terminal.command.

local core = require "core"
local config = require "core.config"
local common = require "core.common"
local style = require "core.style"
local command = require "core.command"
local keymap = require "core.keymap"

-- `process` and `system` are provided as globals by the runtime.
-- (do not `require "process"`, the file in DATADIR is only a stub for the LSP)

config.plugins.terminal = common.merge({
  -- key binding that opens the terminal
  keymap = "f12",
  -- terminal program to use instead of auto-detecting.
  -- nil -> auto-detect; a string -> program name/path; a table -> full argv
  -- ($dir is substituted with the working directory).
  command = nil,
  -- name -> argv template appended to the program. "$dir" is replaced with the
  -- working directory. Terminals that run through a single-instance server
  -- (kitty, konsole, gnome-terminal, xfce4-terminal, ...) need this flag,
  -- otherwise a new window may open at the server's own directory.
  terminals = {
    kitty              = { "--directory", "$dir" },
    konsole            = { "--workdir", "$dir" },
    ["xfce4-terminal"] = { "--working-directory", "$dir" },
    ["gnome-terminal"] = { "--working-directory", "$dir" },
    kgx                = { "--working-directory", "$dir" },
    alacritty          = { "--working-directory", "$dir" },
    foot               = { "--working-directory", "$dir" },
    wezterm            = { "start", "--cwd", "$dir" },
    tilix              = { "--working-directory", "$dir" },
    terminator         = { "--working-directory", "$dir" },
    urxvt              = { "-cd", "$dir" },
  },
  -- order tried when auto-detecting
  candidates = {
    "kitty", "konsole", "xfce4-terminal", "gnome-terminal", "kgx",
    "alacritty", "foot", "wezterm", "tilix", "terminator", "urxvt", "xterm",
  },
}, config.plugins.terminal)

-- --------------------------------------------------------------------------
-- Helpers
-- --------------------------------------------------------------------------

local function notify(icon, color, text)
  core.log_quiet("%s", text)
  local status = core.status_view
  if status and status.visible then
    status:show_message(icon or "", color or style.text, text)
  end
end

local function basename(path)
  return path:match("([^/\\]+)$") or path
end

local function in_path(cmd)
  if cmd:find("[/\\]") then
    local info = system.get_file_info(cmd)
    return info and info.type == "file"
  end
  for dir in (os.getenv("PATH") or ""):gmatch("[^:;]+") do
    local info = system.get_file_info(dir .. PATHSEP .. cmd)
    if info and info.type == "file" then return true end
  end
  return false
end

local function xfce_terminal()
  local base = os.getenv("XDG_CONFIG_HOME") or (HOME and (HOME .. PATHSEP .. ".config"))
  if not base then return nil end
  local fp = io.open(base .. PATHSEP .. "xfce4" .. PATHSEP .. "helpers.rc", "rb")
  if not fp then return nil end
  local data = fp:read("*a")
  fp:close()
  return data and data:match("TerminalEmulator=([^\r\n]+)")
end

-- returns the terminal program to launch, or nil
local function detect_terminal()
  if config.plugins.terminal.command then
    local c = config.plugins.terminal.command
    return type(c) == "table" and c[1] or c
  end
  local env = os.getenv("TERMINAL")
  if env and env ~= "" then return env end
  if in_path("xdg-terminal-exec") then return "xdg-terminal-exec" end
  local xfce = xfce_terminal()
  if xfce and xfce ~= "" and in_path(xfce) then return xfce end
  for _, name in ipairs(config.plugins.terminal.candidates) do
    if in_path(name) then return name end
  end
  return nil
end

-- the directory to open the terminal in, or nil
local function current_dir()
  local view = core.active_view
  local filename = view and view.doc and view.doc.abs_filename
  if filename then return filename:match("^(.*)[/\\]") end
  return core.project_dir
end

local function build_argv(prog, dir)
  local cmd = config.plugins.terminal.command
  local spec
  if type(cmd) == "table" then
    prog = cmd[1]
    spec = { table.unpack(cmd, 2) }
  else
    spec = config.plugins.terminal.terminals[basename(prog)]
  end
  local argv = { prog }
  for _, arg in ipairs(spec or {}) do
    argv[#argv + 1] = arg:gsub("%$dir", function() return dir end)
  end
  return argv
end

local function open_terminal()
  local dir = current_dir()
  if not dir then
    notify("!", style.text, "Terminal: no directory for the current file")
    return
  end

  local prog = detect_terminal()
  if not prog then
    notify("!", style.text, "Terminal: no terminal emulator found")
    return
  end

  local argv = build_argv(prog, dir)
  local proc, errmsg = process.start(argv, {
    cwd = dir,
    stdin = process.REDIRECT_DISCARD,
    stdout = process.REDIRECT_DISCARD,
    stderr = process.REDIRECT_DISCARD,
  })
  if not proc then
    notify("!", style.text, "Terminal: cannot start '" .. argv[1] .. "': " .. (errmsg or "unknown error"))
    return
  end

  -- reap the child without blocking the editor
  core.add_thread(function()
    while proc:running() do coroutine.yield(0.5) end
    proc:wait(0)
  end)
end

-- --------------------------------------------------------------------------
-- Commands
-- --------------------------------------------------------------------------

command.add(nil, {
  ["terminal:open"] = function()
    open_terminal()
  end,
})

keymap.add({ [config.plugins.terminal.keymap] = "terminal:open" })
