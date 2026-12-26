#!/bin/bash
# Double-click in Finder to start the companion in a Terminal window.
cd "$(dirname "$0")" || exit 1
exec python3 revision_companion.py
