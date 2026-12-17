#!/usr/bin/env bash

set -euo pipefail

# Static repository rules: clean root, a single place for defaults, the
# vendored Caddyfile, ASCII, constants only in scripts/lib/config.sh, and
# documentation links. Usage: make test

# shellcheck source=tests/lib.sh
. "$(dirname -- "$0")/lib.sh"

echo "== Repository checks =="
# Clean root: only these tracked entries live in the repository root.
allowed_root=".env.example .gitignore Makefile README.md docker docs make scripts tests"
if git -C "$repo_root" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  extra="$(git -C "$repo_root" ls-files | cut -d/ -f1 | sort -u | while read -r entry; do
    case " $allowed_root " in *" $entry "*) ;; *) printf '%s ' "$entry" ;; esac
  done)"
  if [ -z "$extra" ]; then ok "the repository root holds only: $allowed_root"; else ko "unexpected root entries: $extra"; fi
else
  echo "SKIP  not a git checkout; clean-root check"
fi

# Defaults are written once, in docker/defaults.env.
defaults="$(kv_parse "$ITREE_DEFAULTS_FILE")"
fallbacks="$(grep -nE '\$\{[A-Z_]+:?-' "$repo_root"/docker/docker-compose*.yml || true)"
if [ -z "$fallbacks" ]; then
  ok "compose files carry no fallback defaults (\${VAR:-...})"
else
  ko "fallback defaults in compose files:"
  show "$fallbacks"
fi
managed=" $ITREE_PINNED_KEYS $ITREE_COMPUTED_KEYS "
unknown=""
while read -r var; do
  [ -n "$var" ] || continue
  case "$managed" in *" $var "*) continue ;; esac
  if ! printf '%s\n' "$defaults" | grep -q "^$var="; then
    unknown="$unknown $var"
  fi
done <<EOF
$(grep -ohE '(^|[^$])\$\{[A-Z_][A-Z0-9_]*' "$repo_root"/docker/docker-compose*.yml | sed -E 's/.*\$\{//' | sort -u)
EOF
if [ -z "$unknown" ]; then
  ok "every compose variable is a default, a pin or a computed key"
else
  ko "compose variables without a source:$unknown"
fi
unknown=""
while read -r var; do
  [ -n "$var" ] || continue
  if ! printf '%s\n' "$defaults" | grep -q "^$var="; then
    unknown="$unknown $var"
  fi
done <<EOF
$(sed -nE 's/^#?([A-Z_][A-Z0-9_]*)=.*/\1/p' "$ITREE_EXAMPLE_FILE" | sort -u)
EOF
if [ -z "$unknown" ]; then
  ok ".env.example names only settings of docker/defaults.env"
else
  ko ".env.example names unknown settings:$unknown"
fi
overlap=""
for var in $ITREE_PINNED_KEYS $ITREE_COMPUTED_KEYS; do
  if printf '%s\n' "$defaults" | grep -q "^$var="; then
    overlap="$overlap $var"
  fi
done
pins="$(kv_parse "$ITREE_VERSIONS_FILE" | cut -d= -f1 | sort | tr '\n' ' ')"
want_pins="$(printf '%s\n' "$ITREE_PINNED_KEYS" | tr ' ' '\n' | sort | tr '\n' ' ')"
if [ -z "$overlap" ] && [ "$pins" = "$want_pins" ]; then
  ok "docker/versions.env holds exactly the pinned keys; defaults hold no managed key"
else
  ko "managed keys in defaults:$overlap; versions.env keys: $pins"
fi

# Vendored Caddyfile: removing the marked local blocks restores upstream exactly
stripped="$(awk '/# vl-itree: begin/ { skip = 1 } !skip { print } /# vl-itree: end/ { skip = 0 }' \
  "$ITREE_CADDYFILE")"
got_sha="$(printf '%s\n' "$stripped" | { sha256sum 2>/dev/null || shasum -a 256; } | cut -d' ' -f1)"
if [ "$got_sha" = "$ITREE_CADDYFILE_UPSTREAM_SHA256" ]; then
  ok "docker/Caddyfile minus vl-itree blocks equals upstream $ITREE_CADDYFILE_UPSTREAM_TAG"
else
  ko "docker/Caddyfile differs from upstream outside marked blocks ($got_sha)"
fi

nonascii="$(cd "$repo_root" || exit 1; LC_ALL=C grep -rlI '[^ -~	]' -- README.md docs scripts make Makefile \
  docker tests .env.example .gitignore || true)"
if [ -z "$nonascii" ]; then ok "all repository files are ASCII"; else ko "non-ASCII content in: $nonascii"; fi

# Constants live in scripts/lib/config.sh only: no container name, in-container
# path or runtime file name may appear as a literal in executable script lines.
literals="$(cd "$repo_root" || exit 1; find scripts -name '*.sh' ! -name config.sh -print0 | sort -z \
  | xargs -0 grep -nE 'inventree-(db|server|worker|proxy|cache)|/var/lib/postgresql|/data/caddy|compose\.env|root-ca\.crt|\.env\.(pending|local)|inventree-(volume|dump)|docker-images|"\.data' \
  | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#' || true)"
if [ -z "$literals" ]; then
  ok "scripts take names and paths from scripts/lib/config.sh (no hardcoded literals)"
else
  ko "hardcoded constants outside scripts/lib/config.sh:"
  show "$literals"
fi

# Documentation links: every relative link and #anchor in README.md and docs/
# must resolve (GitHub heading anchors).
broken="$(python3 -I - "$repo_root" <<'PYLINKS'
import os, re, sys
root = sys.argv[1]
files = [os.path.join(root, "README.md")]
for base, _, names in os.walk(os.path.join(root, "docs")):
    files += sorted(os.path.join(base, f) for f in names if f.endswith(".md"))
def anchors(path):
    out, fence = set(), False
    for line in open(path, encoding="ascii"):
        if line.startswith("```"):
            fence = not fence
        elif not fence and re.match(r"#{1,6} ", line):
            title = line.lstrip("#").strip().lower()
            out.add(re.sub(r"[^\w\- ]", "", title).replace(" ", "-"))
    return out
bad = []
for f in files:
    text = re.sub(r"```.*?```", "", open(f, encoding="ascii").read(), flags=re.S)
    for target in re.findall(r"\]\(([^)\s]+)\)", text):
        if re.match(r"[a-z]+://", target):
            continue
        path, _, frag = target.partition("#")
        dest = os.path.normpath(os.path.join(os.path.dirname(f), path)) if path else f
        rel = os.path.relpath(f, root)
        if not os.path.exists(dest):
            bad.append("%s: missing file %s" % (rel, target))
        elif frag and dest.endswith(".md") and frag not in anchors(dest):
            bad.append("%s: missing anchor %s" % (rel, target))
print("\n".join(bad))
PYLINKS
)"
if [ -z "$broken" ]; then
  ok "README.md and docs/: every relative link and anchor resolves"
else
  ko "broken documentation links:"
  show "$broken"
fi

finish
