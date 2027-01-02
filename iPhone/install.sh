#!/bin/bash
# Builds the keyboard for your own iPhone and installs it, over a cable or the same Wi-Fi.
#   iPhone/install.sh         now
#   iPhone/install.sh renew   only when the signature has less than four days left
#   iPhone/install.sh keep    renews it from now on by itself, as long as this Mac is on and the iPhone is near
# A free Apple account is enough. What it signs works for seven days, and the paid one signs for a year.
set -eo pipefail
cd "$(dirname "$0")"
WORK="$HOME/Library/Caches/Downstroke iPhone" LABEL=dev.vihuynh72.downstroke.iphone
APP="$WORK/build/Build/Products/Release-iphoneos/Downstroke.app"

if [ "$1" = keep ]; then
    PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
    rm -f "$PLIST"
    plutil -create xml1 "$PLIST"
    plutil -insert Label -string $LABEL "$PLIST"
    plutil -insert ProgramArguments -json "[\"/bin/bash\", \"$PWD/install.sh\", \"renew\"]" "$PLIST"
    plutil -insert StartInterval -integer 10800 "$PLIST"
    plutil -insert ProcessType -string Background "$PLIST"
    plutil -insert StandardErrorPath -string "$HOME/Library/Logs/Downstroke iPhone.log" "$PLIST"
    plutil -insert StandardOutPath -string "$HOME/Library/Logs/Downstroke iPhone.log" "$PLIST"
    launchctl bootout "gui/$UID/$LABEL" 2>/dev/null || true
    launchctl bootstrap "gui/$UID" "$PLIST"
    echo "It renews itself from now on."
    exit
fi

# When the first of the two signatures in the app ends, in seconds since 1970. 0 when there is no app yet.
ends() {
    local first=0 end
    for profile in "$APP/embedded.mobileprovision" "$APP"/PlugIns/*/embedded.mobileprovision; do
        [ -f "$profile" ] || { echo 0; return; }
        end=$(date -juf %Y-%m-%dT%H:%M:%SZ "$(security cms -D -i "$profile" 2>/dev/null | plutil -extract ExpirationDate raw -)" +%s)
        if [ $first = 0 ] || [ "$end" -lt $first ]; then first=$end; fi
    done
    echo $first
}
left() { echo $((($(ends) - $(date +%s)) / 3600)); }
[ "$1" != renew ] || [ "$(left)" -lt 96 ] || exit 0

PHONE=$(xcrun devicectl list devices --json-output - 2>/dev/null | python3 -c '
import json, sys
text = sys.stdin.read()
devices = json.loads(text[text.index("{"):])["result"]["devices"]
phones = [d["hardwareProperties"]["udid"] for d in devices if d["hardwareProperties"].get("deviceType") == "iPhone" and d["hardwareProperties"].get("reality") == "physical"]
print(phones[0] if phones else "")')
[ -n "$PHONE" ] || { echo "This Mac knows no iPhone. Connect it once with a cable and tap Trust." >&2; exit 1; }
TEAM=$(security find-certificate -c "Apple Development" -p | openssl x509 -noout -subject -nameopt multiline | sed -n 's/^ *organizationalUnitName *= //p')
[ -n "$TEAM" ] || { echo "Sign in to Xcode with your Apple account first: Settings, Accounts." >&2; exit 1; }

# Your names, so that the keyboard writes them right. They stay out of git.
mkdir -p Keyboard/Own
cp "$HOME/Library/Application Support/Downstroke/words.txt" Keyboard/Own/ 2>/dev/null || true

# The iPhone and the Downstroke of this Mac find each other by their public keys. The secret one of the iPhone is made once, and is never shown.
MAC="$HOME/Library/Application Support/Downstroke"
if [ -d "$MAC" ]; then
    xcrun swift - Keyboard/Own/phone-key.txt >"$MAC/iphone.txt" <<'SWIFT'
import CryptoKit
import Foundation
let place = CommandLine.arguments.last!, old = (try? String(contentsOfFile: place, encoding: .utf8)).flatMap { Data(base64Encoded: $0) }
let key = try old.map { try Curve25519.Signing.PrivateKey(rawRepresentation: $0) } ?? .init()
if old == nil, !FileManager.default.createFile(atPath: place, contents: key.rawRepresentation.base64EncodedData(), attributes: [.posixPermissions: 0o600]) { exit(1) }
print(key.publicKey.rawRepresentation.map { String(format: "%02x", $0) }.joined())
SWIFT
    [ -s "$MAC/mac.txt" ] || pgrep -qx Downstroke || open -g -a Downstroke || true
    notifyutil -p dev.vihuynh72.downstroke.paired
    for _ in {1..100}; do [ ! -s "$MAC/mac.txt" ] || break; sleep 0.1; done
    cp "$MAC/mac.txt" Keyboard/Own/ 2>/dev/null || echo "Downstroke on this Mac does not answer, so the iPhone listens without it. Open it and run this again." >&2
fi

# Xcode keeps a signature until it ends. In an empty folder it finds none, and asks Apple for a new one.
if [ "$(left)" -lt 144 ]; then rm -rf "$WORK/profiles"; fi
mkdir -p "$WORK/profiles"
build() {
    xcodebuild -project Downstroke.xcodeproj -scheme Downstroke -configuration Release -derivedDataPath "$WORK/build" -destination "$@" \
        -allowProvisioningUpdates -DVTProvisioningProfileSearchPath="$WORK/profiles" DEVELOPMENT_TEAM="$TEAM" -quiet build 2>&1 | { grep -E "error:" || true; } | sort -u >&2
}
# Apple forgets the devices of a free account after a week. A build for this very iPhone makes them known again.
build generic/platform=iOS || build "id=$PHONE" -destination-timeout 60 -allowProvisioningDeviceRegistration
xcrun devicectl device install app --device "$PHONE" --timeout 120 --quiet "$APP"
echo "$(date "+%F %H:%M") installed, good for $(left) hours"
