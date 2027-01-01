#!/bin/bash
# Tries the cases that stand in cases.txt, and collects all that is there to look at in "out". Each line begins with a fresh app.
cd "$(dirname "$0")/.." || exit 1
export APP="$PWD/build/openwhisper.app"; OUT="$PWD/out"
mkdir -p "$OUT"
swiftc -swift-version 5 live/drive/*.swift -o drive 2>&1 | grep -E "error" ; [ -x drive ] || exit 1
i=0; while read -r line; do i=$((i + 1)); echo "-------- $line"
  # Opened by macOS, the app needs permissions of its own.
  case $line in own\ *) OWN=1 OUT="$OUT/$i" ./drive ${line#own } < /dev/null ;; *) OUT="$OUT/$i" ./drive $line < /dev/null ;; esac
done < live/cases.txt
grep -h "WRONG" "$OUT"/*/report.txt | sort | uniq -c | sort -rn | head -60
cp -R ~/Library/Application\ Support/openwhisper/texts "$OUT/" 2>/dev/null
cp ~/Library/Application\ Support/openwhisper/words.txt "$OUT/" 2>/dev/null
cp ~/Library/Logs/DiagnosticReports/OpenWhisper*.ips "$OUT/" 2>/dev/null; ls "$OUT" | grep ips
log show --last 30m --style compact --predicate 'process == "OpenWhisper" AND messageType >= 16' 2>/dev/null | cut -c1-400 | head -300 > "$OUT/system.log"
rm -f "$OUT"/*/voice-*.aiff
# For the next time.
[ -d ~/models ] || cp -R ~/Library/Application\ Support/openwhisper/models ~/models 2>/dev/null
true
