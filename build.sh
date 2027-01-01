#!/bin/sh
# Builds "build/Downstroke.app" and signs it. "./build.sh install" also puts it in
# Applications and opens it. Apple silicon only.
set -eu
cd "$(dirname "$0")"

APP="build/Downstroke.app"

# The code that MLX runs on the GPU. Xcode cannot compile it without an extra download, so it comes out of the release of MLX
# that Package.swift names. Only that one file is fetched from the archive. A new version has another place in it, and another sum.
MLX="$(sed -n 's|.*/mlx-swift.git", exact: "\([0-9.]*\)".*|\1|p' Package.swift)"
GPU=".build/mlx-$MLX.metallib"
whole() { echo "ab33fa899429b4264e254103ba7d8166b74d8b936bf6e459b1884a70264fd73b  $GPU" | shasum -a 256 -c -s 2>/dev/null; }
if ! whole; then
	mkdir -p .build
	curl -fsSL --retry 3 -r 102002845-103007051 "https://github.com/ml-explore/mlx-swift/releases/download/$MLX/Cmlx.xcframework.zip" |
		tar -xOf - >"$GPU" 2>/dev/null || true
	whole || { echo "The GPU code of MLX $MLX did not arrive whole" >&2; exit 1; }
fi

# When Swift drops its native build system, leave it out here. Then whoever builds needs "xcodebuild -downloadComponent MetalToolchain".
BUILD="-c release --arch arm64 --traits MLX --build-system native"
swift build $BUILD --product Downstroke
BIN="$(swift build $BUILD --show-bin-path)/Downstroke"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Downstroke"
cp "$GPU" "$APP/Contents/Resources/mlx.metallib"
cp -R Fonts Icon/Downstroke.icns "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>ATSApplicationFontsPath</key>
	<string>Fonts</string>
	<key>CFBundleExecutable</key>
	<string>Downstroke</string>
	<key>CFBundleIconFile</key>
	<string>Downstroke</string>
	<key>CFBundleIdentifier</key>
	<string>dev.vihuynh72.dictation</string>
	<key>CFBundleName</key>
	<string>Downstroke</string>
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
	<string>Downstroke writes down what you say while you hold the key. Speech is turned into text on this Mac.</string>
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
	pkill -x Downstroke || true
	rm -rf "/Applications/Downstroke.app"
	cp -R "$APP" /Applications/
	open "/Applications/Downstroke.app"
fi
