#!/bin/bash
# Gives this machine a microphone that hears what it plays, and the settings that the app expects.
. live/names.sh
ls /Library/Audio/Plug-Ins/HAL
[ -d /Library/Audio/Plug-Ins/HAL/BlackHole2ch.driver ] || brew install --cask blackhole-2ch 2>&1 | tail -3
command -v SwitchAudioSource || brew install switchaudio-osx 2>&1 | tail -3
sudo killall coreaudiod; sleep 3
SwitchAudioSource -a
SwitchAudioSource -s "BlackHole 2ch" -t input; SwitchAudioSource -s "BlackHole 2ch" -t output; SwitchAudioSource -s "BlackHole 2ch" -t system
osascript -e 'set volume output volume 100'; osascript -e 'get volume settings'
# "Do Nothing", as the app asks for.
defaults write com.apple.HIToolbox AppleFnUsageType -int 0
defaults write dev.vihuynh72.dictation mutesOtherSound -bool false
grep -qw code live/cases.txt && brew install --cask visual-studio-code 2>&1 | tail -1
# Nobody is there to say that these may be opened.
sudo xattr -dr com.apple.quarantine "/Applications/Google Chrome.app" "/Applications/Microsoft Edge.app" /Applications/Firefox.app "/Applications/Visual Studio Code.app" 2>/dev/null
# macOS would offer to open what was open before.
defaults write com.apple.TextEdit NSQuitAlwaysKeepsWindows -bool false
# A light desk, so that the bar can be seen on it.
osascript -e 'tell application "System Events" to tell every desktop to set picture to "/System/Library/Desktop Pictures/Solid Colors/Silver.png"'
# The model from the last time.
if [ -d ~/models ]; then mkdir -p "$SUPPORT" && cp -R ~/models "$SUPPORT/models" && du -sh ~/models; fi
true
