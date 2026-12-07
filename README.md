# my-lite-xl-plugins

A small collection of plugins for [Lite XL](https://lite-xl.com), the lightweight
text editor.

| Plugin | What it does | Default key |
| --- | --- | --- |
| [build](#build--highlight) | Builds the current file and highlights the lines that failed to compile | `f7` |
| [terminal](#terminal) | Opens a terminal in the folder of the file you are editing | `f12` |

Each plugin lives in its own folder and is a single Lua file. They are
independent: install either or both.

## Requirements

- Lite XL **2.x**
- `build`: a compiler on your `PATH` (e.g. `c++` / `cc`, i.e. `g++` / `gcc`).
- `terminal`: a terminal emulator on your `PATH` (see [Terminal](#terminal)).

## Installation

Lite XL loads every `*.lua` file in its plugins directory:

```
~/.config/lite-xl/plugins/
```

(on Windows that is `%USERPROFILE%\.config\lite-xl\plugins\`).

### Option A — copy

Clone the repo, then copy the plugin files you want:

```sh
git clone https://github.com/zouxtr/my-lite-xl-plugins.git
cd my-lite-xl-plugins

mkdir -p ~/.config/lite-xl/plugins
cp build_plugin/build.lua       ~/.config/lite-xl/plugins/
cp terminl-plugin/terminal.lua  ~/.config/lite-xl/plugins/
```

### Option B — symlink (keeps you on the repo)

```sh
git clone https://github.com/zouxtr/my-lite-xl-plugins.git
cd my-lite-xl-plugins

mkdir -p ~/.config/lite-xl/plugins
ln -sf "$PWD/build_plugin/build.lua"      ~/.config/lite-xl/plugins/build.lua
ln -sf "$PWD/terminl-plugin/terminal.lua" ~/.config/lite-xl/plugins/terminal.lua
```

Then **restart Lite XL** (`ctrl+alt+r`) — plugins are only loaded at startup.

---

## build — highlight

**Builds the current file and highlights the lines that failed to compile.**

Press `f7` (the `build:run` command) and the plugin compiles the current
document with the configured compiler (`g++` / `gcc` by default). Every line the
compiler reports an error on is painted with a translucent **red background**, a
red underline, and a **`[!]` marker** in the gutter. **Hover the marker** to see
that line's diagnostics.

| Command | Default key | Description |
| --- | --- | --- |
| `build:run` | `f7` | Build the current file and highlight errors |
| `build:clear` | *(unbound)* | Remove the highlights |

Features:

- Runs asynchronously, so the editor never blocks.
- Saves the buffer first (optional) so diagnostics match what you see.
- Parses `gcc`/`clang`-style diagnostics (`file:line:col: severity: message`),
  including column-less and `fatal error` forms.
- Discards diagnostics as soon as you edit, and drops stale results if the file
  changed while the compiler was running.
- Configurable language/compiler mapping (not just C/C++).

Configure in `~/.config/lite-xl/init.lua`:

```lua
config.plugins.build = {
  keymap = "f7",                -- key that runs a build
  timeout_ms = 15000,           -- kill the compiler after this many ms
  save_on_build = true,         -- save the buffer before building
  show_warnings = false,        -- also report warnings
  marker = "[!]",               -- gutter symbol
  gutter_width = -1,            -- extra gutter pixels (-1 = auto)
  max_errors_per_line = 1,      -- 1 = first error only, 0 or less = all
  highlight_background = true,  -- paint the error line red
}
```

Add another language:

```lua
config.plugins.build.extensions.rs = "rust"
config.plugins.build.compilers.rust =
  { "rustc", "--edition", "2021", "--emit=metadata", "--error-format=short", "$file" }
```

See [`build_plugin/README.md`](build_plugin/README.md) for the full reference.

---

## terminal

**Opens a terminal in the folder of the file you are editing.**

Press `f12` (the `terminal:open` command, also available from the command
palette `ctrl+shift+p`) and the plugin launches your terminal emulator with its
working directory set to the current file's folder. With no file open it falls
back to the project directory.

> Lite XL has no built-in terminal view, so this opens your **external** terminal
> emulator.

| Command | Default key | Description |
| --- | --- | --- |
| `terminal:open` | `f12` | Open a terminal in the current file's folder |

The terminal is auto-detected (first match wins):

1. `config.plugins.terminal.command` (if set).
2. `$TERMINAL`.
3. `xdg-terminal-exec`.
4. The Xfce **TerminalEmulator** helper (`~/.config/xfce4/helpers.rc`).
5. The first of `kitty`, `konsole`, `xfce4-terminal`, `gnome-terminal`, `kgx`,
   `alacritty`, `foot`, `wezterm`, `tilix`, `terminator`, `urxvt`, `xterm`
   found on `PATH`.

It knows the working-directory flag of each emulator, so single-instance
terminals also open in the right folder.

Configure in `~/.config/lite-xl/init.lua`:

```lua
config.plugins.terminal = {
  keymap = "f12",              -- key that opens the terminal
  command = nil,               -- nil = auto-detect; or a terminal name/argv
  candidates = { "kitty", "konsole", "xfce4-terminal", "xterm" },
}
```

Force a specific terminal, or full control over its arguments (`$dir` becomes
the current file's folder):

```lua
config.plugins.terminal.command = "konsole"
-- or
config.plugins.terminal.command = { "kitty", "--directory", "$dir" }
```

See [`terminl-plugin/README.md`](terminl-plugin/README.md) for the full reference.

## License

Use them however you like.
