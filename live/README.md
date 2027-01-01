# Try the whole app

Runs the built app on a machine of GitHub's, with real keys, a microphone (BlackHole hears what the Mac plays), the real speech model and real apps. Never run it on a Mac that somebody uses: it takes the keyboard, the pointer, the sound and the clipboard.

- `cases.txt`: what is tried. Each line begins with a fresh app. `start` starts it, and the other names are in `drive/Cases.swift`.
- A line that begins with `own` lets macOS open the app, so that it needs permissions of its own, as on the Mac of a person. Otherwise it has those of the shell.
- `drive/`: `Hands` does what a person does, `Eyes` reads what stands in the field, on the clipboard, in the history and in the bar. The rest are the cases.
- `page.html`, `serve.py`: a page with the kinds of fields that the web has. `reader.command`: a program in a terminal that reads lines. `claude`: speaks like Claude Code.

What comes back (`out/`): for each line a `report.txt`, pictures of the screen, and a `sheet-….png` with all that the bar has shown; the texts of the history, reports of crashes, and what macOS has logged about the app.
