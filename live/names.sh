# What the app and its folder are called, taken from the sources, so that the name stands nowhere else here.
cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 1
NAME=$(sed -n 's/^APP="build\/\(.*\)\.app"$/\1/p' build.sh)
export APP="$PWD/build/$NAME.app" PROGRAM=$(sed -n '/CFBundleExecutable/{n;s/.*<string>\(.*\)<\/string>.*/\1/p;}' build.sh)
export SUPPORT="$HOME/Library/Application Support/$(sed -n 's/.*standardFolder = .*appending(path: "\(.*\)").*/\1/p' Sources/DictationKit/Archive/Archive.swift)"
