```
▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄▄
█░▄▄█░██░█░▄▄█░████░▄▄▄█░▄▄▀█░██░█░▄▄▄█░▄▄
█░▄██░██░█░▄▄█░████░█▄▀█░▀▀░█░██░█░█▄▀█░▄▄
█▄████▄▄▄█▄▄▄█▄▄███▄▄▄▄█▄██▄██▄▄▄█▄▄▄▄█▄▄▄
▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀▀
```

[![Anthropic](https://img.shields.io/badge/Anthropic-Claude_Code-D97757?logo=anthropic&logoColor=white)](https://claude.com/claude-code)
[![Plugin](https://img.shields.io/badge/Claude_Code-Plugin-8A63D2)](https://docs.claude.com/en/docs/claude-code/plugins)
[![Version](https://img.shields.io/badge/version-0.2.0-blue)](.claude-plugin/plugin.json)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](https://opensource.org/licenses/MIT)

[![macOS](https://img.shields.io/badge/macOS-supported-000000?logo=apple&logoColor=white)](#requirements)
[![Linux](https://img.shields.io/badge/Linux-supported-FCC624?logo=linux&logoColor=black)](#requirements)
[![Windows](https://img.shields.io/badge/Windows-supported-0078D6?logo=windows&logoColor=white)](#requirements)
[![WSL](https://img.shields.io/badge/WSL-supported-4D4D4D?logo=linux&logoColor=white)](#requirements)
[![Shell: Bash](https://img.shields.io/badge/shell-bash-4EAA25?logo=gnubash&logoColor=white)](scripts/statusline.sh)
[![Shell: PowerShell](https://img.shields.io/badge/shell-PowerShell-5391FE?logo=powershell&logoColor=white)](scripts/statusline.ps1)
[![Zero deps](https://img.shields.io/badge/runtime_deps-jq_%7C_git-lightgrey)](#requirements)

>A cross-platform Claude Code status line with folder, git branch, model, effort, and color-coded context use and 5-hour and 7-day limits left, with optional progress bars.

```
my-project │ (main*) │ Opus 5.5 │ effort medium │ ctx 28% │ 5h left 53% resets 2h14m │ 7d left 81% │ +120 -34
```

- **ctx** is how much of the context window is used: green under 50%, yellow 50–79%, red at 80%+.
- **5h left / 7d left** are how much of each rate limit is left: green at 50%+, yellow 20–49%, red under 20%. The 5h bar also shows when the window resets.
- **effort** is green at the model's default (medium on Opus 5.5 and Haiku 5.5, high on other models), yellow below it, red above it.
- A `*` after the branch means the repo has uncommitted changes.
- `+N -N` is lines added and removed this session.

Items Claude Code doesn't send are left out. For example, 5h and 7d only appear on a Claude.ai subscription, after the first reply.

### Progress bars (optional)

Progress bars are off by default, since the colored percentage carries the same information and the bars add about 36 columns. To turn them on, set `FUELGAUGE_BARS=1`:

```
my-project │ (main*) │ Opus 5.5 │ effort medium │ ctx ███░░░░░░░  28% │ 5h left █████░░░░░  53% resets 2h14m │ 7d left ████████░░  81% │ +120 -34
```

- **macOS / Linux / WSL:** put the variable in front of the command in `~/.claude/settings.json`: `"command": "FUELGAUGE_BARS=1 ${CLAUDE_PLUGIN_ROOT}/scripts/statusline.sh"`. Or `export FUELGAUGE_BARS=1` in your shell profile.
- **Windows:** run `setx FUELGAUGE_BARS 1` once, then restart Claude Code.

### Debugging missing 5h / 7d limits

The 5h and 7d items appear only when Claude Code includes `rate_limits` in the JSON it sends to the status line. That happens for Claude.ai Pro and Max subscribers, after the first model reply in a session. Until that first reply, fuelgauge shows the last values it saw, marked with `~` (for example `5h left ~70%`), and drops any window that has reset since. The saved values live in `~/.cache/fuelgauge/` (`%LOCALAPPDATA%\fuelgauge\` on Windows). To see what Claude Code actually sends, set `FUELGAUGE_DEBUG=1` the same way as `FUELGAUGE_BARS` above. Each refresh then writes the input to `fuelgauge-input.json` in your temp directory (`$TMPDIR` or `/tmp` on macOS / Linux, `%TEMP%` on Windows).

## Demo

![fuelgauge status line](demo.png)

## Why?

Claude Code's rate limits are per-5h and per-7d. Blowing through your weekly budget without noticing is a real problem this keeps it in your face.

## Install

```
/plugin marketplace add adityaarakeri/fuelgauge
/plugin install fuelgauge
/fuelgauge:setup
```

Restart Claude Code after setup.

## Requirements

- **macOS / Linux / WSL**: `jq` and `git`
- **Windows (native PowerShell)**: `git` on PATH, PowerShell 5.1 or 7+
- **Claude Code v1.2.80+** for 5h/7d (older versions leave them out)

## Does this cost tokens or hit rate limits?

No. The status line runs locally, reads data Claude Code already has, and makes zero API calls. Updates are throttled to at most every 300ms and only fire when conversation messages update.

## Uninstall

```
/fuelgauge:uninstall
/plugin uninstall fuelgauge
```

## Manual setup (without the slash command)

Add to `~/.claude/settings.json`:

**Unix:**
```json
{
  "statusLine": {
    "type": "command",
    "command": "${CLAUDE_PLUGIN_ROOT}/scripts/statusline.sh",
    "padding": 0
  }
}
```

**Windows:**
```json
{
  "statusLine": {
    "type": "command",
    "command": "powershell -NoProfile -ExecutionPolicy Bypass -File \"${CLAUDE_PLUGIN_ROOT}\\scripts\\statusline.ps1\"",
    "padding": 0
  }
}
```

## License

MIT
