#!/bin/bash
# lib/config.sh — read/write ~/.config/claudes/instances. Source, do not execute.
CLAUDES_CONFIG="${CLAUDES_CONFIG:-$HOME/.config/claudes/instances}"

config_init() {
  mkdir -p "$(dirname "$CLAUDES_CONFIG")"
  [ -f "$CLAUDES_CONFIG" ] || printf '# suffix\tcolor\tprofile-dir\n' > "$CLAUDES_CONFIG"
}

# suffix -> every line of the list except that suffix's row. The first field is compared as text (any case,
# like the launcher's file name), never as a pattern: a suffix may contain a dot.
_config_without() {
  S="$1" LC_ALL=C awk 'BEGIN { s = tolower(ENVIRON["S"]) } tolower($1) != s' "$CLAUDES_CONFIG"
}

config_set() { # suffix color profile — upsert (replace existing row for suffix)
  config_init
  local tmp; tmp="$(mktemp)"
  _config_without "$1" > "$tmp" || { rm -f "$tmp"; return 1; }
  printf '%s\t%s\t%s\n' "$1" "$2" "$3" >> "$tmp"
  mv "$tmp" "$CLAUDES_CONFIG"
}

config_remove() { # suffix
  config_init
  local tmp; tmp="$(mktemp)"
  _config_without "$1" > "$tmp" || { rm -f "$tmp"; return 1; }
  mv "$tmp" "$CLAUDES_CONFIG"
}

config_each() { # callback -> called as: callback suffix color profile
  config_init
  local cb="$1" s c p
  while IFS=$' \t' read -r s c p _; do
    [ -z "$s" ] && continue
    case "$s" in \#*) continue;; esac
    "$cb" "$s" "$c" "$p"
  done < "$CLAUDES_CONFIG"
}

config_list() {
  config_init
  grep -vE '^[[:space:]]*(#|$)' "$CLAUDES_CONFIG" || true
}
