#!/bin/bash

# Required parameters:
# @raycast.schemaVersion 1
# @raycast.title New Meeting Note
# @raycast.mode silent

# Optional parameters:
# @raycast.icon 🗓️
# @raycast.packageName Obsidian
# @raycast.argument1 { "type": "text", "placeholder": "Project" }
# @raycast.argument2 { "type": "text", "placeholder": "Title", "optional": true }
# @raycast.argument3 { "type": "text", "placeholder": "Date (default today)", "optional": true }

# Documentation:
# @raycast.description Create a meeting note under a project's meetings/ folder, log it on the project page, and open it in Neovide. The project is matched against projects/<name>/index.md, so its folder name or anything that slugifies to it will do.
# @raycast.author riley

IMPL="$HOME/dotfiles/bin/raycast/old/new-note-impl.sh"

project="${1-}"
title="${2-}"
date_value="${3-}"

args=()
[ -n "$date_value" ] && args+=(--date "$date_value")

exec "$IMPL" new-meeting "${args[@]}" -- "$project" "$title"
