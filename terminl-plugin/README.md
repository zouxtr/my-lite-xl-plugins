# lite-xl-terminal

A small [Lite XL](https://lite-xl.com) plugin that **opens a terminal in the
folder of the file you are editing**.

Trigger the `terminal:open` command (bound to `f12` by default, and available
in the command palette via `ctrl+shift+p`) and the plugin launches your terminal
emulator with its working directory set to the current file's folder. With no
file open it falls back to the project directory.

> Lite XL has no built-in terminal view, so this opens your **external**
> terminal emulator. The default terminal is detected automatically (see below).

## Features

- Opens a terminal in the current file's folder (or the project root).
- Uses your default terminal emulator, with a single config value to override it.
- Knows the cwd flag of common emulators (`kitty`, `konsole`, `xfce4-terminal`,
  `gnome-terminal`, `alacritty`, `foot`, `wezterm`, ...), so single-instance
  terminals also open in the right folder.
- Runs detached: never blocks the editor.

## Requirements

- Lite XL 2.x
- A terminal emulator on your `PATH` (one of the auto-detected ones below).

## Installation

Copy (or symlink) `terminal.lua` into your Lite XL plugins directory:

```sh
cp terminal.lua ~/.config/lite-xl/plugins/
```

or, to keep editing it from the repo:

```sh
ln -s "$PWD/terminal.lua" ~/.config/lite-xl/plugins/terminal.lua
```

Lite XL loads every `*.lua` file in `plugins/` automatically.

## Usage

| Command | Default key | Description |
| --- | --- | --- |
| `terminal:open` | `f12` | Open a terminal in the current file's folder |

## Terminal detection

The plugin picks the terminal in this order (first match wins):

1. `config.plugins.terminal.command` (if set).
2. The `$TERMINAL` environment variable.
3. `xdg-terminal-exec` (the XDG default-terminal helper).
4. The Xfce **TerminalEmulator** helper (`~/.config/xfce4/helpers.rc`).
5. The first of `kitty`, `konsole`, `xfce4-terminal`, `gnome-terminal`, `kgx`,
   `alacritty`, `foot`, `wezterm`, `tilix`, `terminator`, `urxvt`, `xterm`
   found on `PATH`.

## Configuration

Override any of these in your `~/.config/lite-xl/init.lua`:

```lua
config.plugins.terminal = {
  keymap = "f12",                 -- key that opens the terminal
  command = nil,                  -- nil = auto-detect; or a terminal name/argv
  candidates = { "kitty", "konsole", "xfce4-terminal", "xterm" },  -- search order
}
```

| Option | Type | Default | Description |
| --- | --- | --- | --- |
| `keymap` | string | `"f12"` | Key binding that triggers `terminal:open`. |
| `command` | string\|table\|nil | `nil` | Terminal to use. `nil` = auto-detect; a string = program name/path; a table = full argv (`$dir` is substituted). |
| `candidates` | table | see above | Order tried when auto-detecting. |
| `terminals` | table | see file | Program name -> cwd argv template (`$dir` is substituted). |

### Forcing a terminal

```lua
config.plugins.terminal.command = "konsole"
```

or, for full control over the arguments (`$dir` becomes the current file's
folder):

```lua
config.plugins.terminal.command = { "kitty", "--directory", "$dir", "--single-instance", "no" }
```
