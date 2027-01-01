#!/bin/sh
# Builds "build/openwhisper.app" and signs it. "./build.sh install" also puts it in
# Applications and opens it. Apple silicon only.
set -eu
cd "$(dirname "$0")"

APP="build/openwhisper.app"
swift build -c release --arch arm64 --product OpenWhisper
BIN="$(swift build -c release --arch arm64 --show-bin-path)/OpenWhisper"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/OpenWhisper"
cp -R Fonts "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>ATSApplicationFontsPath</key>
	<string>Fonts</string>
	<key>CFBundleExecutable</key>
	<string>OpenWhisper</string>
	<key>CFBundleIdentifier</key>
	<string>dev.vihuynh72.dictation</string>
	<key>CFBundleName</key>
	<string>openwhisper</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>0.1.0</string>
	<key>CFBundleVersion</key>
	<string>0.1.0</string>
	<key>LSMinimumSystemVersion</key>
	<string>26.0</string>
	<key>LSUIElement</key>
	<true/>
	<key>NSMicrophoneUsageDescription</key>
	<string>openwhisper writes down what you say while you hold the key. Speech is turned into text on this Mac.</string>
</dict>
</plist>
PLIST

# macOS ties the permissions you give to the signature. An ad hoc signature is new
# with every build and loses them, so use the Apple Development identity if there is one.
IDENTITY="$(security find-identity -v -p codesigning | sed -n 's/.*"\(Apple Development[^"]*\)".*/\1/p' | head -1)"
codesign --force --sign "${IDENTITY:--}" "$APP"
codesign --verify --strict "$APP"
if [ -n "$IDENTITY" ]; then
	echo "Built $APP, signed with your Apple Development identity"
else
	echo "Built $APP, signed ad hoc: macOS will ask for permissions again after each build"
fi

if [ "${1:-}" = install ]; then
	pkill -x OpenWhisper || true
	rm -rf "/Applications/openwhisper.app"
	cp -R "$APP" /Applications/
	open "/Applications/openwhisper.app"
fi
