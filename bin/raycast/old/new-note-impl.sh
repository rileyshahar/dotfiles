#!/bin/bash

# Shared by new-book.sh, new-meeting.sh and new-article.sh.
#
# Not a Raycast script command itself: it declares no @raycast headers, so
# Raycast skips it the same way it skips open-media-impl.sh.
#
#   new-note-impl.sh SCRIPT_NAME [OPTION...] -- [POSITIONAL...]
#
# Runs one of the vault's note-creating scripts with --no-open and opens the
# note it reports in a fresh Neovide window. The scripts normally hand off to
# the editor with execvp(), which would keep the Raycast script command running
# until Neovide quit, so the opening happens here instead.

set -uo pipefail

VAULT="$HOME/notes/old/life"

# Raycast does not necessarily inherit your normal interactive shell PATH.
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"

fail() {
  echo "Error: $1" >&2
  exit 1
}

# API keys, kept out of the repo. Not required: without it new-book falls back
# to Google Books' anonymous quota, which is shared network-wide and does run
# out. See secrets.env itself for what goes in it.
SECRETS="$HOME/dotfiles/bin/raycast/secrets.env"
if [[ -r "$SECRETS" ]]; then
  # -a exports every variable the file sets, so the note scripts inherit them.
  set -a
  # shellcheck source=/dev/null
  . "$SECRETS"
  set +a
fi

# A key left at the placeholder is worse than no key at all: Google rejects
# every request with a 400 instead of serving the anonymous quota.
if [[ "${GOOGLE_BOOKS_API_KEY-}" == "PUT-YOUR-KEY-HERE" ]]; then
  unset GOOGLE_BOOKS_API_KEY
fi

[[ $# -ge 1 ]] || fail "No script name given."

script_name="$1"
shift

script="$VAULT/scripts/$script_name"
[[ -x "$script" ]] || fail "Could not run $script"

if [[ -x "/Applications/Neovide.app/Contents/MacOS/neovide" ]]; then
  NEOVIDE_BIN="/Applications/Neovide.app/Contents/MacOS/neovide"
else
  NEOVIDE_BIN="$(command -v neovide)"
fi

[[ -n "$NEOVIDE_BIN" ]] || fail "Could not find Neovide."

# The scripts write their warnings to stderr, which is worth keeping: an
# article whose page published no byline still creates a usable note.
output="$("$script" --no-open "$@" 2>&1)"
status=$?

if [[ $status -ne 0 ]]; then
  printf '%s\n' "$output" >&2
  exit $status
fi

note_rel="$(printf '%s\n' "$output" | sed -n 's/^Created //p' | head -1)"
[[ -n "$note_rel" ]] || fail "$script_name did not report a new note."

note_abs="$VAULT/$note_rel"
[[ -f "$note_abs" ]] || fail "$script_name reported a note that is not there: $note_rel"

# Intentionally not --reuse-instance, matching daily.sh: a brand new note
# always gets its own window.
"$NEOVIDE_BIN" --fork "$note_abs"

# Raycast's silent mode shows the last line of output as a HUD, so the line
# naming the new note goes last.
printf '%s\n' "$output" | grep -v '^Created ' || true
echo "Created $note_rel"
