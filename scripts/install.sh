#!/bin/bash
# Installs Unload. Your friend runs:  bash ~/Downloads/unload/install.sh
set -euo pipefail
cd "$(dirname "$0")"

bold=$'\033[1m'; green=$'\033[32m'; yellow=$'\033[33m'; reset=$'\033[0m'
fail() { printf '%sCould not install Unload:%s %s\n' "$yellow" "$reset" "$*"; exit 1; }

[ "$(uname)" = "Darwin" ] || fail "Unload only runs on macOS."
major=$(sw_vers -productVersion | cut -d. -f1)
[ "$major" -ge 14 ] || fail "it needs macOS 14 (Sonoma) or newer. This Mac has $(sw_vers -productVersion)."
[ -f ./unload ] || fail "the file 'unload' is missing next to install.sh. Unzip the whole download first."

# Where to put it: where an older Unload already is, else a folder already on PATH that we can
# write to (Homebrew's, usually), else ~/.local/bin (added to PATH below).
DEST=""
if existing=$(command -v unload 2>/dev/null) && [ -w "$(dirname "$existing")" ]; then
  DEST=$(dirname "$existing")
else
  # Known places first, then any other folder on PATH inside the home folder.
  IFS=: read -ra path_dirs <<< "$PATH"
  home_dirs=()
  for d in "${path_dirs[@]}"; do case "$d" in "$HOME"/*) home_dirs+=("$d") ;; esac; done
  for d in /opt/homebrew/bin /usr/local/bin "$HOME/.local/bin" "$HOME/bin" ${home_dirs[@]+"${home_dirs[@]}"}; do
    case ":$PATH:" in *":$d:"*) if [ -d "$d" ] && [ -w "$d" ]; then DEST="$d"; break; fi ;; esac
  done
fi
NEW_PATH=0
if [ -z "$DEST" ]; then DEST="$HOME/.local/bin"; mkdir -p "$DEST"; NEW_PATH=1; fi

# Copy without the "downloaded from the internet" mark: Unload isn't notarized by Apple yet,
# so with that mark macOS would refuse to start it. Only the unload file itself is affected.
cp -X ./unload "$DEST/unload"
chmod 755 "$DEST/unload"
xattr -c "$DEST/unload" 2>/dev/null || true
"$DEST/unload" --version >/dev/null 2>&1 || fail "it was copied to $DEST but did not start."

if [ "$NEW_PATH" = 1 ]; then
  case "${SHELL:-/bin/zsh}" in */bash) RC="$HOME/.bash_profile" ;; *) RC="$HOME/.zshrc" ;; esac
  grep -q '# Added by Unload' "$RC" 2>/dev/null || printf '\n# Added by Unload\nexport PATH="$HOME/.local/bin:$PATH"\n' >> "$RC"
fi

echo
echo "${green}✓${reset} ${bold}Unload $("$DEST/unload" --version) is installed.${reset}"
echo
if [ "$NEW_PATH" = 1 ]; then
  echo "  Open a ${bold}new Terminal window${reset} (⌘N), then type:  ${bold}unload${reset}"
else
  echo "  Now type:  ${bold}unload${reset}"
fi
echo
echo "  It shows what's using your disk and what's safe to remove."
echo "  Nothing is deleted unless you select it and type yes."
echo "  To remove Unload later:  unload uninstall"
echo
