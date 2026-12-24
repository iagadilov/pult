# Contributing to Pult

Small pull requests are welcome, first ones too. Look for issues labeled
[good first issue](https://github.com/iagadilov/pult/labels/good%20first%20issue).
Write a line in the issue before you start, so two people do not do the same work.

## Set up

```bash
git clone https://github.com/iagadilov/pult.git
cd pult
swift build
swift test
.build/debug/pult --selftest --lang en
```

You need a Mac with Xcode or Command Line Tools. A notch is not required: on other screens Pult draws
a fake one in the middle of the top edge. You can work on most of the UI without Claude Code, on made-up data:

```bash
.build/debug/pult --snapshot out/shots --lang en         # every view as PNG
.build/debug/pult --snapshot-glass out/glass --lang en   # the glass panel over different backgrounds
```

Only one copy of Pult runs at a time. Quit the installed one (gear menu, Quit Pult) before you start
`.build/debug/pult`.

## Rules that protect users

Pult reads people's work conversations, so some things are not up for discussion:

1. **No network.** No requests, no telemetry, no update checks.
2. **No third-party packages.**
3. **Claude's files are read-only.** Pult writes only to `~/.session-pult`.
4. **No new way to start other programs** (`Process`, AppleScript) without a reason in the pull request.
5. **No approving permissions for the user.** Pult opens a session; the decision is made there.
6. **Only made-up data in tests and pictures.** Never paste real session names, transcripts
   or your `state.json` into an issue or a pull request.

`./scripts/check-promises.sh` checks rules 1, 2 and 4, and runs on every pull request. A person checks the rest.

## Where things are

| Path | What it does |
|---|---|
| `Sources/PultCore/Rules.swift` | decides the state of a session: waiting, loose end, running, unread |
| `Sources/PultCore/Sources.swift` | reads Claude's files and `claude agents --json` |
| `Sources/PultCore/TerminalJump.swift` | how to reach a terminal tab, as pure functions |
| `Sources/PultCore/Overlay.swift`, `Goals.swift` | the user's marks, goals and tasks |
| `Sources/PultCore/Focus.swift` | focus timer and time per goal |
| `Sources/pult/IslandPanel.swift` | the window in the notch: hover, keyboard, clicks |
| `Sources/pult/PanelViews.swift`, `GoalsViews.swift`, `SummaryViews.swift` | the open panel |
| `Sources/pult/SessionOpener.swift` | opens the session you clicked |

Logic goes to `PultCore` with a test. `pult` only draws and connects.

## Text in the interface

Every label has a Russian and an English version side by side: `L("Открыть", "Open")`.
If you do not speak Russian, put the English text in both places and say so in the pull request.
A maintainer will add the translation.

## Testing the running app

Test commands press keys and edit goals, so they are off by default. Turn them on for yourself:

```bash
touch ~/.session-pult/debug
pult --send tab:goals
pult --send key:esc
rm ~/.session-pult/debug
```

Here `pult` is the binary of the running copy, for example `~/Applications/Pult.app/Contents/MacOS/pult`.
These commands open the panel on top of your screen. Your marks are in `~/.session-pult/state.json`:
copy the file first if you care about them. `~/.session-pult/health.json` shows what Pult saw on the last poll.

## Pull request checklist

- `swift test` and `.build/debug/pult --selftest --lang en` pass.
- New logic has a test.
- A change you can see has a before and after picture from `--snapshot`.
- One pull request does one thing.

Checks on your first pull request start after a maintainer approves them. If a check fails with
"The job was not acquired by Runner", GitHub had no free Mac: it is not your code, and a maintainer will restart it.
