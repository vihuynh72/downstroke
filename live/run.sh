#!/bin/bash
# Tries the cases that stand in cases.txt, one after the other, and collects all that is there to look at in "out".
cd "$(dirname "$0")/.." || exit 1
export OUT="$PWD/out" APP="$PWD/build/openwhisper.app"
mkdir -p "$OUT"
swiftc -swift-version 5 live/drive/*.swift -o drive 2>&1 | grep -E "error" ; [ -x drive ] || exit 1
./drive $(cat live/cases.txt)
cp -R ~/Library/Application\ Support/openwhisper/texts "$OUT/" 2>/dev/null
cp ~/Library/Application\ Support/openwhisper/words.txt "$OUT/" 2>/dev/null
cp ~/Library/Logs/DiagnosticReports/*.ips "$OUT/" 2>/dev/null; ls "$OUT" | grep ips
log show --last 30m --style compact --predicate 'process == "OpenWhisper" AND messageType >= 16' 2>/dev/null | cut -c1-400 | head -300 > "$OUT/system.log"
rm -f "$OUT"/voice-*.aiff
# For the next time.
[ -d ~/models ] || cp -R ~/Library/Application\ Support/openwhisper/models ~/models 2>/dev/null
true
