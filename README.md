# lite-xl-build

A small [Lite XL](https://lite-xl.com) plugin that **builds the current file and
highlights the lines that failed to compile**, without leaving the editor.

Trigger the `build:run` command (bound to `ctrl+s` by default) and the plugin
compiles the current document with the configured compiler (g++ / gcc by
default). Every line the compiler reports an error on is:

- painted with a translucent **red background** and a red underline, and
- given a **`[!]` marker** in the gutter.

**Hover the `[!]` marker** to pop up the diagnostics reported for that line.

## Features

- Runs the build asynchronously, so the editor never blocks.
- Saves the buffer first (optional) so diagnostics match what you see.
- Parses `gcc`/`clang`-style diagnostics (`file:line:col: severity: message`),
  including column-less and `fatal error` forms; ignores `note:` and caret lines.
- Highlights error lines and shows the message on hover.
- Discards diagnostics as soon as you edit, and drops stale results if the file
  changed while the compiler was running.
- Configurable language/compiler mapping (not just C/C++).

## Requirements

- Lite XL 2.x
- A compiler on your `PATH`, e.g. `c++` / `cc` (that is `g++` / `gcc`).

## Installation

Copy (or symlink) `build.lua` into your Lite XL plugins directory:

```sh
cp build.lua ~/.config/lite-xl/plugins/
```

or, to keep editing it from the repo:

```sh
ln -s "$PWD/build.lua" ~/.config/lite-xl/plugins/build.lua
```

Lite XL loads every `*.lua` file in `plugins/` automatically.

## Usage

| Command | Default key | Description |
| --- | --- | --- |
| `build:run` | `ctrl+s` | Build the current file and highlight errors |
| `build:clear` | *(unbound)* | Remove the highlights |

> Note: `ctrl+s` is also Lite XL's default `doc:save`, so the plugin *prepends*
> its command and `ctrl+s` now saves **and** builds. Bind another key if you
> prefer, e.g. `keymap = "f7"`.

## Configuration

Override any of these in your `~/.config/lite-xl/init.lua`:

```lua
config.plugins.build = {
  keymap = "ctrl+s",            -- key that runs a build
  timeout_ms = 15000,           -- kill the compiler after this many ms
  save_on_build = true,         -- save the buffer before building
  show_warnings = false,        -- also report warnings
  marker = "[!]",               -- gutter symbol ("!" costs no extra width)
  gutter_width = -1,            -- extra gutter pixels (-1 = auto)
  max_errors_per_line = 1,      -- 1 = first error only, 0 or less = all
  highlight_background = true,  -- paint the error line red
}
```

| Option | Type | Default | Description |
| --- | --- | --- | --- |
| `keymap` | string | `"ctrl+s"` | Key binding that triggers `build:run`. |
| `timeout_ms` | integer | `15000` | Kill the compiler after this many milliseconds. |
| `save_on_build` | boolean | `true` | Save the document before building. |
| `show_warnings` | boolean | `false` | Also highlight warnings (and show them on hover). |
| `marker` | string | `"[!]"` | Symbol drawn in the gutter on failing lines. |
| `gutter_width` | integer | `-1` | Extra pixels reserved in the gutter. `-1` = just enough for the marker; `>= 0` = exactly that many pixels. |
| `max_errors_per_line` | integer | `1` | How many diagnostics to keep per line. `1` = only the first; `0` or less = all. |
| `highlight_background` | boolean | `true` | Tint failing lines with a translucent red background. |
| `extensions` | table | C/C++ | File extension -> compiler id. |
| `compilers` | table | `cc`/`c++` | Compiler id -> argv (`$file` and `$dir` are substituted). |

## Adding another language

Add the extension and a compiler command:

```lua
config.plugins.build.extensions.rs = "rust"
config.plugins.build.compilers.rust =
  { "rustc", "--edition", "2021", "--emit=metadata", "--error-format=short", "$file" }
```

The command's output must contain lines like `path:line:col: error: message`
(the usual `gcc`/`clang`/`rustc --error-format=short` format).

## How it works

1. `build:run` resolves the compiler from the file extension and starts it with
   `process.start` (Lite XL's non-blocking process API), capturing stdout/stderr.
2. A coroutine drains the output while the process runs (with a timeout).
3. The output is parsed into a `{ [line] = { diagnostics... } }` table.
4. `DocView:draw_line_body` paints the line, `DocView:draw_line_gutter` draws the
   marker, and `DocView:draw_overlay` draws the hover popup.

## Notes

- The default compilers run with `-fsyntax-only`, so no binary is produced and
  no `a.out` is left behind. This catches compile/syntax errors but not linker
  errors. Use a full compile command in `compilers` if you also want linking.
- Colors can be themed: `style.build_error`, `style.build_warning`,
  `style.build_ok`, `style.build_error_bg`.
