#!/bin/bash

# Required parameters:
# @raycast.schemaVersion 1
# @raycast.title New Article Note
# @raycast.mode silent

# Optional parameters:
# @raycast.icon 📰
# @raycast.packageName Obsidian
# @raycast.argument1 { "type": "text", "placeholder": "Article URL" }
# @raycast.argument2 { "type": "dropdown", "placeholder": "Status", "optional": true, "data": [{"title": "To read", "value": "to-read"}, {"title": "Read", "value": "read"}, {"title": "Reference", "value": "reference"}] }
# @raycast.argument3 { "type": "text", "placeholder": "Tags, comma separated", "optional": true }

# Documentation:
# @raycast.description Create an article note in articles/ from a URL's own metadata tags and open it in Neovide. Sites that refuse automated requests will fail here; write those up from a terminal with scripts/new-article --manual.
# @raycast.author riley

IMPL="$HOME/dotfiles/bin/raycast/old/new-note-impl.sh"

url="${1-}"
status="${2-}"
tags="${3-}"

args=()
[ -n "$status" ] && args+=(--status "$status")
[ -n "$tags" ] && args+=(--tags "$tags")

exec "$IMPL" new-article "${args[@]}" -- "$url"
