-- mod-version:3
-- build.lua - build the current file and highlight the lines that failed.
--
-- Trigger the "build:run" command (bound to F7 by default) to compile the
-- current document with the configured compiler (g++ / gcc by default).
-- Every line the compiler reports an error on is painted red and gets a
-- "[!]" marker in the gutter. Hover the marker to pop up the diagnostics of
-- that line. "max_errors_per_line" controls whether only the first error of a
-- line is kept (1, default) or every error (0 or less).

local core = require "core"
local config = require "core.config"
local common = require "core.common"
local style = require "core.style"
local command = require "core.command"
local keymap = require "core.keymap"
local Doc = require "core.doc"
local DocView = require "core.docview"

-- `process` and `system` are provided as globals by the runtime.
-- (do not `require "process"`, the file in DATADIR is only a stub for the LSP)

config.plugins.build = common.merge({
  -- key binding that triggers a build
  keymap = "ctrl+s",
  -- kill the compiler after this many milliseconds
  timeout_ms = 15000,
  -- save the current document before building so diagnostics match the buffer
  save_on_build = true,
  -- report warnings too (they are highlighted in a different color)
  show_warnings = false,
  -- symbol drawn in the gutter on lines that failed.
  -- a single-character marker costs no extra gutter width; "[!]" needs a bit more
  marker = "[!]",
  -- extra pixels reserved in the gutter for the marker:
  --   -1   -> automatic (just enough for the marker; a 1-char marker needs none)
  --   >= 0 -> force exactly this many extra pixels
  gutter_width = -1,
  -- how many diagnostics to keep per line:
  --   1        -> only the first error of each line (default)
  --   0 or less -> every error of the line
  max_errors_per_line = 1,
  -- paint the whole error line with a translucent red background
  highlight_background = true,
  -- file extension (lowercase) -> compiler id
  extensions = {
    c = "c", h = "c",
    cpp = "cpp", cc = "cpp", cxx = "cpp", ["c++"] = "cpp",
    hpp = "cpp", hh = "cpp", hxx = "cpp", ["h++"] = "cpp",
    inl = "cpp", ipp = "cpp",
  },
  -- compiler id -> argv, "$file" and "$dir" are substituted before running
  compilers = {
    c   = { "cc",  "-fsyntax-only", "-fdiagnostics-color=never", "$file" },
    cpp = { "c++", "-fsyntax-only", "-fdiagnostics-color=never", "$file" },
  },
}, config.plugins.build)

-- colors (can be overridden by a color scheme)
style.build_error    = style.build_error    or { common.color "#ff5555" }
style.build_warning  = style.build_warning  or { common.color "#e5c07b" }
style.build_ok       = style.build_ok       or { common.color "#8fdc8f" }
style.build_error_bg = style.build_error_bg or { common.color "rgba(255, 80, 80, 0.14)" }

-- doc -> { [line] = { severity = "error", message = "...", col = number } }
-- weak keys so the table is cleaned up when a document is closed.
local diagnostics = setmetatable({}, { __mode = "k" })

-- --------------------------------------------------------------------------
-- Compiler output parsing
-- --------------------------------------------------------------------------

-- Parses the compiler output and returns a table keyed by line number plus the
-- number of diagnostics. Only the first diagnostic of a line is stored.
local function parse_diagnostics(output, filename)
  local target = common.normalize_path(filename)
  local by_line, count = {}, 0
  for line in (output .. "\n"):gmatch("([^\n]*)\n") do
    line = line:gsub("\r$", "")
    local file, lnum, col, severity, message = line:match("^(.-):(%d+):(%d+):%s*([%a][%w ]-):%s*(.*)$")
    if not file then
      -- compilers may omit the column, e.g. "file.c:12: error: ..."
      file, lnum, severity, message = line:match("^(.-):(%d+):%s*([%a][%w ]-):%s*(.*)$")
    end
    if file and common.normalize_path(file) == target then
      severity = severity:lower()
      local keep = severity == "error" or severity == "fatal error"
                 or (config.plugins.build.show_warnings and severity == "warning")
      local n = tonumber(lnum)
      if keep and n then
        local list = by_line[n]
        if not list then
          list = {}
          by_line[n] = list
        end
        local limit = config.plugins.build.max_errors_per_line
        if limit <= 0 or #list < limit then
          list[#list + 1] = { severity = severity, message = message, col = col and tonumber(col) }
          count = count + 1
        end
      end
    end
  end
  return by_line, count
end

local function get_compiler(filename)
  local ext = filename:match("%.([%w+]+)$")
  if not ext then return nil end
  local id = config.plugins.build.extensions[ext:lower()]
  if not id then return nil end
  return config.plugins.build.compilers[id]
end

local function build_argv(spec, filename, dir)
  local argv = {}
  for i = 1, #spec do
    argv[i] = spec[i]:gsub("%$%a+", function(name)
      if name == "$file" then return filename end
      if name == "$dir" then return dir end
      return name
    end)
  end
  return argv
end

local function notify(icon, color, text)
  core.log_quiet("%s", text)
  local status = core.status_view
  if status and status.visible then
    status:show_message(icon or "", color or style.text, text)
  end
end

-- --------------------------------------------------------------------------
-- Building
-- --------------------------------------------------------------------------

local function build(view)
  local doc = view and view.doc
  if not doc then return end

  local filename = doc.abs_filename
  if not filename then
    notify("!", style.build_error, "Build: save the file before building")
    return
  end

  local spec = get_compiler(filename)
  if not spec then
    notify("!", style.build_error, "Build: no compiler configured for this file type")
    return
  end

  if config.plugins.build.save_on_build and doc:is_dirty() then
    doc:save()
  end

  local dir = filename:match("^(.*)[/\\]") or core.project_dir
  local argv = build_argv(spec, filename, dir)
  local change_id = doc:get_change_id()

  local proc, errmsg = process.start(argv, {
    cwd = dir,
    stdin = process.REDIRECT_DISCARD,
    stdout = process.REDIRECT_PIPE,
    stderr = process.REDIRECT_PIPE,
  })
  if not proc then
    notify("!", style.build_error, "Build: cannot start '" .. argv[1] .. "': " .. (errmsg or "unknown error"))
    return
  end

  notify("", style.dim, "Building " .. doc:get_name() .. " ...")

  local timeout = config.plugins.build.timeout_ms / 1000
  core.add_thread(function()
    local chunks = {}
    local deadline = system.get_time() + timeout
    local timed_out = false

    while true do
      local got = false
      while true do
        local data = proc:read_stdout(8192)
        if not data then break end
        chunks[#chunks + 1] = data
        got = true
      end
      while true do
        local data = proc:read_stderr(8192)
        if not data then break end
        chunks[#chunks + 1] = data
        got = true
      end

      if not proc:running() and not got then break end
      if system.get_time() > deadline then
        proc:kill()
        timed_out = true
        break
      end
      coroutine.yield(0.01)
    end

    if timed_out then
      notify("!", style.build_error, "Build: timed out after " .. config.plugins.build.timeout_ms .. "ms")
      return
    end

    -- the document changed while building, the diagnostics are stale
    if doc:get_change_id() ~= change_id then return end

    local by_line, count = parse_diagnostics(table.concat(chunks), filename)
    diagnostics[doc] = next(by_line) and by_line or nil
    core.redraw = true

    if count == 0 then
      notify("!", style.build_ok, "Build ok: " .. doc:get_name() .. " has no errors")
    else
      notify("!", style.build_error,
        string.format("Build: %d error%s in %s", count, count == 1 and "" or "s", doc:get_name()))
    end
  end)
end

-- --------------------------------------------------------------------------
-- Drawing the diagnostics
-- --------------------------------------------------------------------------

local function diag_color(diag)
  return diag.severity == "warning" and style.build_warning or style.build_error
end

-- returns the list of diagnostics stored for a given line, if any
local function diag_list(self, line)
  local diags = diagnostics[self.doc]
  return diags and diags[line]
end

local base_draw_line_body = DocView.__build_base_draw_line_body or DocView.draw_line_body
DocView.__build_base_draw_line_body = base_draw_line_body
function DocView:draw_line_body(line, x, y)
  local list = diag_list(self, line)
  if list and config.plugins.build.highlight_background then
    renderer.draw_rect(x + self.scroll.x, y, self.size.x, self:get_line_height(), style.build_error_bg)
  end

  local result = base_draw_line_body(self, line, x, y)

  if list then
    local lh = self:get_line_height()
    local thickness = math.max(1, math.floor(SCALE))
    local endx = x + self:get_col_x_offset(line, math.huge)
    renderer.draw_rect(x, y + lh - thickness, endx - x, thickness, diag_color(list[1]))
  end
  return result
end

-- reserve room in the gutter for the marker
local base_get_gutter_width = DocView.__build_base_get_gutter_width or DocView.get_gutter_width
DocView.__build_base_get_gutter_width = base_get_gutter_width
function DocView:get_gutter_width()
  local width, padding = base_get_gutter_width(self)
  local extra = config.plugins.build.gutter_width
  if extra == nil or extra < 0 then
    -- automatic: reuse the gutter's existing left padding, so the marker only
    -- widens the gutter by what it actually needs (a 1-character marker: none)
    local font = self:get_font()
    local need = font:get_width(config.plugins.build.marker) + font:get_width(" ")
    extra = math.max(0, need - padding)
  end
  return width + extra, padding
end

local base_draw_line_gutter = DocView.__build_base_draw_line_gutter or DocView.draw_line_gutter
DocView.__build_base_draw_line_gutter = base_draw_line_gutter
function DocView:draw_line_gutter(line, x, y, width)
  local result = base_draw_line_gutter(self, line, x, y, width)
  local list = diag_list(self, line)
  if list then
    local font = self:get_font()
    local marker = config.plugins.build.marker
    common.draw_text(font, diag_color(list[1]), marker, "left", x, y, font:get_width(marker), self:get_line_height())
  end
  return result
end

-- remember which error line the mouse is hovering over the gutter
local base_on_mouse_moved = DocView.__build_base_on_mouse_moved or DocView.on_mouse_moved
DocView.__build_base_on_mouse_moved = base_on_mouse_moved
function DocView:on_mouse_moved(x, y, ...)
  base_on_mouse_moved(self, x, y, ...)
  local line = nil
  if diagnostics[self.doc] then
    local gw = self:get_gutter_width()
    if x >= self.position.x and x <= self.position.x + gw then
      local resolved = self:resolve_screen_position(x, y)
      if diag_list(self, resolved) then line = resolved end
    end
  end
  if line ~= self.build_diag_line then
    self.build_diag_line = line
    core.redraw = true
  end
end

local base_on_mouse_left = DocView.__build_base_on_mouse_left or DocView.on_mouse_left
DocView.__build_base_on_mouse_left = base_on_mouse_left
function DocView:on_mouse_left()
  if self.build_diag_line then
    self.build_diag_line = nil
    core.redraw = true
  end
  if base_on_mouse_left then base_on_mouse_left(self) end
end

local function draw_popup(self, line, list)
  local font = style.font
  local lh = font:get_height()
  local padx, pady = style.padding.x, style.padding.y
  local rows, maxw = {}, 0
  for i, diag in ipairs(list) do
    local text = diag.message
    if diag.col then text = text .. "   (column " .. diag.col .. ")" end
    rows[i] = text
    maxw = math.max(maxw, font:get_width(text))
  end
  local w = maxw + padx * 2
  local h = #rows * lh + pady * 2
  local edge = math.max(1, math.floor(SCALE))
  local bg = style.background3 or style.background2 or style.background

  local _, ly = self:get_line_screen_position(line)
  local bx = self.position.x + self:get_gutter_width()
  bx = common.clamp(bx, self.position.x, math.max(self.position.x, self.position.x + self.size.x - w))
  local by = common.clamp(ly, self.position.y, math.max(self.position.y, self.position.y + self.size.y - h))

  renderer.draw_rect(bx, by, w, h, bg)
  renderer.draw_rect(bx, by, w, edge, style.build_error)
  renderer.draw_rect(bx, by, edge, h, style.build_error)
  renderer.draw_rect(bx + w - edge, by, edge, h, style.build_error)
  renderer.draw_rect(bx, by + h - edge, w, edge, style.build_error)

  local ty = by + pady
  for i, row in ipairs(rows) do
    renderer.draw_text(font, row, bx + padx, ty, diag_color(list[i]))
    ty = ty + lh
  end
end

local base_draw_overlay = DocView.__build_base_draw_overlay or DocView.draw_overlay
DocView.__build_base_draw_overlay = base_draw_overlay
function DocView:draw_overlay()
  base_draw_overlay(self)
  if self.build_diag_line then
    local list = diag_list(self, self.build_diag_line)
    if list then draw_popup(self, self.build_diag_line, list) end
  end
end

-- drop stale diagnostics as soon as the text is edited
local base_on_text_change = Doc.__build_base_on_text_change or Doc.on_text_change
Doc.__build_base_on_text_change = base_on_text_change
function Doc:on_text_change(type)
  if diagnostics[self] then
    diagnostics[self] = nil
    core.redraw = true
  end
  return base_on_text_change(self, type)
end

-- --------------------------------------------------------------------------
-- Commands
-- --------------------------------------------------------------------------

command.add(DocView, {
  ["build:run"] = function(view)
    build(view)
  end,
  ["build:clear"] = function(view)
    if view and view.doc then
      diagnostics[view.doc] = nil
      core.redraw = true
    end
  end,
})

keymap.add({ [config.plugins.build.keymap] = "build:run" })
