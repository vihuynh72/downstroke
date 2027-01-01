#!/bin/sh
# Runs every check that CI runs. Use it before each commit.
set -e
cd "$(dirname "$0")"
# Swift 6.4 gives the second of two properties the closure of the first, without a word, when both stand in one declaration.
if grep -rnE '^    ([a-z]+(\(set\))? )*(let|var) .*= .*\{.*\}.*, [A-Za-z]+(: .*)? = .*\{ *[^ }]' Sources Tests; then
    echo "Give each of these properties a line of its own." >&2
    exit 1
fi
swift build --build-tests
# One after the other on the machine that runs CI. It is slow, and some tests measure time.
swift test --skip-build ${CI:+--no-parallel}
