#!/bin/zsh

# Required parameters:
# @raycast.schemaVersion 1
# @raycast.title Open Daily Note in Neovide
# @raycast.mode silent

# Optional parameters:
# @raycast.icon 📓
# @raycast.packageName Obsidian
# @raycast.description Open today's Obsidian daily note in the appropriate Neovide window

# Raycast does not necessarily inherit your normal interactive shell PATH.
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"

# -----------------------------------------------------------------------------
# Configuration
# -----------------------------------------------------------------------------

# Leave blank to use the currently active Obsidian vault.
#
# Or set this to a vault name, for example:
# VAULT_NAME="My Notes"
VAULT_NAME="Life"

# -----------------------------------------------------------------------------
# Helpers
# -----------------------------------------------------------------------------

fail() {
  echo "Error: $1" >&2
  exit 1
}

# -----------------------------------------------------------------------------
# Find executables BEFORE defining any wrappers around them
# -----------------------------------------------------------------------------

# Obsidian's official macOS CLI registration normally creates this symlink.
if [[ -x "/usr/local/bin/obsidian" ]]; then
  OBSIDIAN_BIN="/usr/local/bin/obsidian"
else
  OBSIDIAN_BIN="$(whence -p obsidian 2>/dev/null)"
fi

[[ -n "$OBSIDIAN_BIN" ]] || \
  fail "Could not find the Obsidian CLI."

NVIM_BIN="$(whence -p nvim 2>/dev/null)"
[[ -n "$NVIM_BIN" ]] || \
  fail "Could not find nvim."

if [[ -x "/Applications/Neovide.app/Contents/MacOS/neovide" ]]; then
  NEOVIDE_BIN="/Applications/Neovide.app/Contents/MacOS/neovide"
else
  NEOVIDE_BIN="$(whence -p neovide 2>/dev/null)"
fi

[[ -n "$NEOVIDE_BIN" ]] || \
  fail "Could not find Neovide."

# -----------------------------------------------------------------------------
# Obsidian CLI wrapper
# -----------------------------------------------------------------------------

run_obsidian() {
  if [[ -n "$VAULT_NAME" ]]; then
    "$OBSIDIAN_BIN" "vault=$VAULT_NAME" "$@"
  else
    "$OBSIDIAN_BIN" "$@"
  fi
}

# -----------------------------------------------------------------------------
# Determine today's daily-note path
# -----------------------------------------------------------------------------

if ! VAULT_ROOT="$(run_obsidian vault info=path 2>&1)"; then
  fail "Could not determine the Obsidian vault path. Obsidian said: $VAULT_ROOT"
fi

[[ -n "$VAULT_ROOT" ]] || \
  fail "Obsidian returned an empty vault path."

if ! DAILY_PATH="$(run_obsidian daily:path 2>&1)"; then
  fail "Could not determine today's daily note path. Obsidian said: $DAILY_PATH"
fi

[[ -n "$DAILY_PATH" ]] || \
  fail "Obsidian returned an empty daily note path."

VAULT_ROOT="${VAULT_ROOT%/}"

if [[ "$DAILY_PATH" == /* ]]; then
  NOTE="$DAILY_PATH"
else
  NOTE="$VAULT_ROOT/$DAILY_PATH"
fi

# -----------------------------------------------------------------------------
# Create today's daily note through Obsidian if it doesn't exist.
#
# This lets Obsidian apply your Daily Notes configuration/template instead of
# creating an empty file ourselves.
# -----------------------------------------------------------------------------

if [[ ! -f "$NOTE" ]]; then
  if ! CREATE_OUTPUT="$(run_obsidian daily 2>&1)"; then
    fail "Obsidian could not create today's daily note. Obsidian said: $CREATE_OUTPUT"
  fi

  # Give Obsidian a brief opportunity to finish writing the file.
  for _ in {1..40}; do
    [[ -f "$NOTE" ]] && break
    sleep 0.05
  done

  [[ -f "$NOTE" ]] || \
    fail "Obsidian ran the daily command, but the note was not created at: $NOTE"
fi

# -----------------------------------------------------------------------------
# Discover running Neovim servers
# -----------------------------------------------------------------------------

SERVERS="$(
  "$NVIM_BIN" \
    --clean \
    --headless \
    '+lua io.write(table.concat(vim.fn.serverlist({ peer = true }), "\n"))' \
    '+qa!' \
    2>/dev/null
)"

# Escape single quotes for a Vimscript single-quoted string.
NOTE_ESCAPED="${NOTE//\'/\'\'}"
NOTE_VIM="'$NOTE_ESCAPED'"

# -----------------------------------------------------------------------------
# Reuse an existing Neovide ONLY if it already has today's note loaded.
# -----------------------------------------------------------------------------

for SERVER in ${(f)SERVERS}; do
  [[ -z "$SERVER" ]] && continue

  MATCH="$(
    "$NVIM_BIN" \
      --server "$SERVER" \
      --remote-expr \
      "exists('g:neovide') && bufloaded($NOTE_VIM)" \
      2>/dev/null
  )"

  if [[ "$MATCH" == "1" ]]; then
    # --remote uses :drop, so Neovim switches to the existing buffer/window
    # rather than opening a duplicate.
    "$NVIM_BIN" \
      --server "$SERVER" \
      --remote "$NOTE" \
      >/dev/null 2>&1

    # Bring this specific Neovide window to the foreground.
    "$NVIM_BIN" \
      --server "$SERVER" \
      --remote-expr "execute('NeovideFocus')" \
      >/dev/null 2>&1

    exit 0
  fi
done

# -----------------------------------------------------------------------------
# No existing Neovide instance has today's note loaded.
# Start a fresh Neovide instance.
#
# Intentionally do NOT use --reuse-instance.
# -----------------------------------------------------------------------------

"$NEOVIDE_BIN" --fork "$NOTE"
