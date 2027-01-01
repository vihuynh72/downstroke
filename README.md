# openwhisper

Dictation for the Mac: hold a key, talk, and the text is where your cursor is. Speech is turned into text on your Mac, so it is free and nothing you say leaves it.

It is being built right now. This version has its sign in the menu bar and does not listen yet.

## Build it

You need an Apple silicon Mac with macOS 26 or later, and Xcode 27.

```sh
./build.sh install
```

This builds the app, signs it with your Apple Development identity if you have one, puts it in Applications and opens it. You quit it from its menu.

`./check.sh` runs every test.

## The parts

- `DictationKit` is a library: hearing, words, and writing at the cursor. It shows nothing by itself, so other apps can use it.
- `OpenWhisper` is the app.

## Licence

[MIT](LICENSE). What it uses from others is in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
