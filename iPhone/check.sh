#!/bin/sh
# Builds the keyboard for the simulator, which needs no Apple account.
set -e
cd "$(dirname "$0")"
xcodebuild -project Downstroke.xcodeproj -scheme Downstroke -destination 'generic/platform=iOS Simulator' -derivedDataPath ../build/iphone \
    CODE_SIGNING_ALLOWED=NO SWIFT_TREAT_WARNINGS_AS_ERRORS=YES SWIFT_SUPPRESS_WARNINGS=NO -quiet build
echo "The keyboard builds."
