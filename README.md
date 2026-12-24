# Pult

[Русская версия](README.ru.md)

A control panel for your Claude Code sessions that lives in the MacBook notch.
It answers one question: **which session needs me right now, and which goal does it belong to?**

![Sessions waiting for an answer](docs/waiting.png)

Pult is an independent project. It is not made or endorsed by Anthropic.

## What it does

- **Two numbers next to the notch**: how many sessions wait for you, how many are running.
- **The question itself**, not just a status. You see what each session asks before you open it.
- **Loose ends**: sessions that ended with a request which you read but never answered.
- **One click to the session**: a Claude app tab, a Warp, Terminal or iTerm2 tab, or a background session through `claude attach`.
- **Goals** with tasks. Sessions are grouped by goal.
- **Focus**: hold one goal for 25 or 50 minutes. Only its events pop up. If you spend more than 20 seconds in a session of another goal, Pult asks whether to go back or switch.
- **Status page**: everything on one screen, by goal. Copy it as text or run `pult --summary`.

| Goals and focus | Status |
|---|---|
| ![Goals](docs/goals.png) | ![Status](docs/status.png) |

## Install

Needs a Mac with Xcode or Command Line Tools, and Claude Code.

Built and used on macOS 26 with Xcode 27. The code targets macOS 14 and falls back to a plain blur
where system glass is missing. On macOS 15 it builds, passes the tests and draws every view on GitHub's machines,
but nobody has used it there day to day. macOS 14 is untested. Reports are welcome.

```bash
git clone https://github.com/iagadilov/pult.git
cd pult
./scripts/make-app.sh --install    # builds and puts Pult.app in ~/Applications
./scripts/autostart.sh install     # starts it now and at every login
```

To remove it:

```bash
./scripts/autostart.sh remove
rm -rf ~/Applications/Pult.app ~/.session-pult
```

## Use

| To | Do |
|---|---|
| Open the panel | rest the mouse on the notch, click it, or press ⌥⇧S |
| Open a session | click its row, or press 1-9 when the panel is pinned |
| Hide a session | the clock hides it until tomorrow, the tick removes it until it wakes up |
| See the status page | the Status button, or S |
| Start a focus | the Focus button, or the timer on a goal |
| Add a goal | N on the Goals tab |
| Change language, limits, glass, hover | the gear menu |

A panel opened by hover never takes the keyboard, so it does not interrupt your typing.

## Privacy

Everything stays on your Mac. Pult makes no network requests and uses no API keys.
It only reads these files and never writes to them:

- `claude agents --json`
- `~/.claude/sessions/*.json`
- `~/.claude/projects/*/<id>.jsonl`, for the text of the question
- `~/Library/Application Support/Claude/claude-code-sessions/`

When you click a terminal session, Pult asks macOS for the environment of that process, keeps one variable,
`WARP_FOCUS_URL`, to find its Warp tab, and drops the rest without saving it. It does not look there at any other time,
unless you create `~/.session-pult/debug` yourself: then every poll does it, to fill the troubleshooting file.
For Terminal and iTerm2 macOS asks once whether Pult may control the terminal.
Your goals, marks and time log live in `~/.session-pult/`, next to `health.json`, a small status file for troubleshooting.

## Limits

- Jumping to a terminal tab and attaching to a background session is new. The logic has tests, but it has not been
  tried by hand in every terminal. If a click opens the wrong place, please open an issue.
- The app files are an internal format and may change. Pult then shows a warning instead of crashing.
- Time per goal counts Claude app tabs only. Terminals do not say which tab is open.
- In terminals other than Warp, Terminal and iTerm2 a click brings the app forward but does not pick the tab.
- `claude` is looked up in `~/.local/bin`, `/opt/homebrew/bin`, `/usr/local/bin` and `~/.claude/local`. If yours lives elsewhere (nvm, for example), Pult says “claude was not found”; a symlink in `~/.local/bin` fixes it.

## Contribute

Start with [CONTRIBUTING.md](CONTRIBUTING.md) and the
[good first issues](https://github.com/iagadilov/pult/labels/good%20first%20issue).

## Develop

```bash
swift test                         # logic
.build/debug/pult --selftest       # the same calls the panel makes, in memory, no window
.build/debug/pult --snapshot-glass out/shots --lang en
```

`Sources/PultCore` holds the logic and has no UI. `Sources/pult` is the app.

## License

[MIT](LICENSE)
