# Downstroke

Dictation for the Mac: hold a key, talk, and the text is where your cursor is. Speech is turned into text on your Mac, so it is free and what you dictate never leaves it.

It is being built right now, and it works already.

## Use it

| Keys | What they do |
| --- | --- |
| Hold fn | Talk. The text is written when you let go. |
| Hold fn and Control | Scribe: say what you want to have written, changed or answered. |
| Either of them twice | It goes on listening until you press fn again. |
| Escape | Throws away what you are saying. A longer one stays in your texts. |
| Left Control and left Command | Writes the last text once more. |

- **It keeps your names.** They stand in `words.txt`, and a name that you put right by hand is learned.
- **It cleans up what you say**, and more of it in a mail than in a terminal: an "um", a word said twice, "at three, no, at four".
- **Your texts** are in the menu bar, with search and with the sound. They stay on your Mac until you delete them.

**Scribe is the exception to what stays on your Mac.** What you say to it goes to Claude, with the text of the window in front and a page about you if you have written one. It runs on [Claude Code](https://claude.com/claude-code) and your own plan. Without it the small model in macOS writes.

## Build it

You need an Apple silicon Mac with macOS 26 or later, and Xcode 27.

```sh
./build.sh install
```

This builds the app, signs it with your Apple Development identity if you have one, puts it in Applications and opens it. At the first start the bar at the bottom of the screen says what macOS has to allow.

`./check.sh` runs every test.

## On the iPhone

A keyboard with a Talk button above the letters. One tap to talk, one when you are done, and the text stands at the cursor, in the app you are in. Speech is turned into text on the iPhone, or on your own Mac.

Every key has the size and the place that it has on the English keyboard of iOS, and slips are put right when a word is over. Delete right after that brings back what you have typed.

It goes on listening while you look something up in another app, until you tap Done. iOS lets only an app do that, not a keyboard, so the first Talk opens Downstroke for a moment and you swipe back. For the next ten minutes Talk works at once. In the app you can choose for how long, or switch it off: then Talk never leaves the app you are in, and stops when you do.

```sh
iPhone/install.sh        # builds it for your iPhone and installs it
iPhone/install.sh keep   # and renews it by itself
```

A free Apple account in Xcode is enough. What it signs works for seven days, so `keep` installs it again every few days, whenever this Mac is on and the iPhone is in the same Wi-Fi. Then open Downstroke on the iPhone, which says what to switch on.

When Downstroke runs on this Mac too, `install.sh` pairs the two, and the large speech model of the Mac writes what you say on the iPhone, at home and in any other network. They find each other through the free public servers of [iroh](https://www.iroh.computer), which see the addresses of both but cannot read what goes between them, and the Mac answers only your iPhone and keeps nothing. When the Mac is off or too slow, the text comes from the iPhone as before.

## The parts

- `DictationKit` is a library: hearing, words, and writing at the cursor. It shows nothing by itself, so other apps can use it.
- `Downstroke` is the app.
- `iPhone` is the keyboard, with a small app that sets it up. It uses the words and the clean-up of `DictationKit`.

## Licence

[MIT](LICENSE). What it uses from others is in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
