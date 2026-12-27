#!/usr/bin/env bash
# Sets up this Mac from the dotfiles. Safe to run again.
#
#   ./setup.sh          install packages and link configs
#   ./setup.sh --links  only link configs
set -euo pipefail

DOTFILES="$(cd "$(dirname "$0")" && pwd -P)"
failed=0

# Links $2 to $1. Leaves anything that isn't already a symlink alone.
link() {
  local src="$1" dest="$2"
  if [ -L "$dest" ]; then
    if [ "$dest" -ef "$src" ]; then
      echo "ok      $dest"
      return
    fi
  elif [ -e "$dest" ]; then
    echo "SKIPPED $dest already exists; move it and run this again" >&2
    failed=1
    return
  fi
  mkdir -p "$(dirname "$dest")"
  ln -sfn "$src" "$dest"
  echo "linked  $dest"
}

link_configs() {
  local name
  for name in cookiecutter fish git nvim pandoc tridactyl; do
    link "$DOTFILES/$name" "$HOME/.config/$name"
  done
  link "$DOTFILES/hammerspoon" "$HOME/.hammerspoon"
}

if [ "${1:-}" = "--links" ]; then
  link_configs
  exit "$failed"
fi

if ! command -v brew >/dev/null; then
  if [ -x /opt/homebrew/bin/brew ]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
  else
    echo "Install Homebrew first: https://brew.sh" >&2
    exit 1
  fi
fi

if ! brew bundle --file="$DOTFILES/Brewfile"; then
  echo "Some packages failed to install; see above. Carrying on." >&2
  failed=1
fi
git -C "$DOTFILES" submodule update --init hammerspoon/Spoons/Hammerflow.spoon
link_configs

fish_path="$(brew --prefix)/bin/fish"
"$fish_path" -c 'type -q fisher; or curl -sL https://raw.githubusercontent.com/jorgebucaran/fisher/main/functions/fisher.fish | source; fisher update'

cat <<EOF

Left to do by hand:
  - Make fish the login shell:
      echo $fish_path | sudo tee -a /etc/shells
      chsh -s $fish_path
  - Open Hammerspoon and Karabiner-Elements and grant their permissions.
  - Then write the Karabiner rules: cd $DOTFILES/karabiner-ts && deno task main
  - Copy or create ~/.ssh/id_ed25519. Git signs commits with it.
  - Add bin/raycast to Raycast's script directories.
  - Run :nativeinstall for Tridactyl in Firefox.
EOF
exit "$failed"
