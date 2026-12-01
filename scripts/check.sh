#!/usr/bin/env bash
# Smoke check for the scripts: does everything still parse and start?
# Run it after changing a tool or the shared lib: ./scripts/check.sh (or `p4 check`).
# It only parses files and asks each tool for its help text; nothing is changed.

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$ROOT/lib/colors/colors.sh"

failed=0
pass() { p4_success "$1"; }
fail() { p4_error "$1"; failed=$((failed + 1)); }

p4_title "Syntax"
for f in "$ROOT"/bin/* "$ROOT"/libexec/*.sh "$ROOT"/lib/*/*.sh "$ROOT"/tmux/*.sh "$ROOT"/install.sh "$ROOT"/check.sh; do
  [ -f "$f" ] || continue
  if out=$(bash -n "$f" 2>&1); then pass "${f#"$ROOT"/}"; else fail "${f#"$ROOT"/}: $out"; fi
done
if command -v zsh >/dev/null 2>&1; then
  for f in "$ROOT"/completions/*; do
    if out=$(zsh -n "$f" 2>&1); then pass "${f#"$ROOT"/}"; else fail "${f#"$ROOT"/}: $out"; fi
  done
fi

echo
p4_title "Tools start and print help"
for f in "$ROOT"/libexec/p4*.sh; do
  name=$(basename "$f" .sh)
  grep -q "^# P4_DESC:" "$f" || fail "$name: no '# P4_DESC:' line, so 'p4' cannot describe it"
  if out=$(bash "$ROOT/bin/p4" "$name" --help 2>&1 </dev/null) && [ -n "$out" ]; then
    pass "$name --help"
  else
    fail "$name --help failed or printed nothing: $(echo "$out" | head -2)"
  fi
done

echo
p4_title "Every tool has a short name on the PATH"
for f in "$ROOT"/libexec/p4*.sh; do
  name=$(basename "$f" .sh)
  if command -v "$name" >/dev/null 2>&1; then
    pass "$name"
  else
    fail "$name is not on the PATH (Mac: run install.sh. PC: add it to p4Tools in home.nix)"
  fi
done

echo
if [ "$failed" -eq 0 ]; then
  p4_success "All checks passed."
else
  p4_error "$failed check(s) failed."
  exit 1
fi
