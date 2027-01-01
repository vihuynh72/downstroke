#!/bin/bash
# A program in a terminal that reads lines, as Claude Code does. Its sign stands in the title.
exec python3 -c '
import sys
sys.stdout.write("\033]0;\u2733 Lines\007"); print("It reads lines. Each one that is sent comes back.", flush=True)
while True:
    try: line = input("> ")
    except EOFError: break
    print("GOT:", repr(line), flush=True)
'
