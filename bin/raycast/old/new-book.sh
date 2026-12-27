#!/bin/bash

# Required parameters:
# @raycast.schemaVersion 1
# @raycast.title New Book Note
# @raycast.mode silent

# Optional parameters:
# @raycast.icon 📖
# @raycast.packageName Obsidian
# @raycast.argument1 { "type": "text", "placeholder": "Title, or an AO3 work URL" }
# @raycast.argument2 { "type": "dropdown", "placeholder": "Status", "optional": true, "data": [{"title": "To read", "value": "to-read"}, {"title": "Reading", "value": "reading"}, {"title": "Finished", "value": "finished"}, {"title": "Abandoned", "value": "abandoned"}] }
# @raycast.argument3 { "type": "text", "placeholder": "Result # (default 1)", "optional": true }

# Documentation:
# @raycast.description Create a book note in books/ from Google Books, or from AO3 given a work URL, and open it in Neovide. Raycast has no terminal to show the search results in, so this takes the first match; give a result number to take a later one instead.
# @raycast.author riley

IMPL="$HOME/dotfiles/bin/raycast/old/new-note-impl.sh"

query="${1-}"
status="${2-}"
pick="${3-}"

args=()
[ -n "$status" ] && args+=(--status "$status")

if [ -n "$pick" ]; then
  case "$pick" in
    *[!0-9]*|'') echo "Result # must be a whole number, not: $pick" >&2; exit 1 ;;
  esac
  args+=(--pick "$pick")
else
  args+=(--yes)
fi

exec "$IMPL" new-book "${args[@]}" -- "$query"
