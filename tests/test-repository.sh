#!/usr/bin/env bash

set -euo pipefail

# Static repository rules: clean root, a single place for defaults, the
# vendored Caddyfile, ASCII, constants only in scripts/lib/config.sh, and
# documentation links. Usage: make test

# shellcheck source=tests/lib.sh
. "$(dirname -- "$0")/lib.sh"

echo "== Repository checks =="
# Clean root: only these tracked entries live in the repository root.
allowed_root=".env.example .github .gitignore AGENTS.md CLAUDE.md GEMINI.md Makefile README.md docker docs make scripts tests"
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

nonascii="$(cd "$repo_root" || exit 1; LC_ALL=C grep -rlI '[^ -~	]' -- README.md AGENTS.md CLAUDE.md GEMINI.md docs \
  scripts make Makefile docker tests .env.example .gitignore .github || true)"
if [ -z "$nonascii" ]; then ok "all repository files are ASCII"; else ko "non-ASCII content in: $nonascii"; fi

# CI workflows (docs/guide/testing.md): every action is pinned by its full commit SHA, like the
# images, and no workflow reads a secret; the gate itself is make ci.
workflows="$repo_root/.github/workflows"
unpinned="$(grep -nE '^[[:space:]-]*uses:' "$workflows"/*.yml 2>/dev/null \
  | grep -vE 'uses:[[:space:]]*[A-Za-z0-9_.-]+/[A-Za-z0-9_./-]+@[0-9a-f]{40}([[:space:]]|$)' || true)"
secrets_used="$(grep -nE 'secrets\.' "$workflows"/*.yml 2>/dev/null || true)"
if [ ! -f "$workflows/ci.yml" ] || ! grep -qE '^[[:space:]]*run: make ci$' "$workflows/ci.yml"; then
  ko ".github/workflows/ci.yml does not run make ci"
elif [ -n "$unpinned$secrets_used" ]; then
  ko "CI workflows: actions not pinned by commit SHA, or secrets read:"
  show "$unpinned" "$secrets_used"
else
  ok "the CI workflow runs make ci, pins every action by commit SHA and reads no secret"
fi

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

# Documentation links: every relative link and #anchor in README.md, the agent files and docs/
# must resolve (GitHub heading anchors).
broken="$(python3 -I - "$repo_root" <<'PYLINKS'
import os, re, sys
root = sys.argv[1]
files = [os.path.join(root, f) for f in ("README.md", "AGENTS.md", "CLAUDE.md", "GEMINI.md")]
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
  ok "README.md, agent files and docs/: every relative link and anchor resolves"
else
  ko "broken documentation links:"
  show "$broken"
fi

# Plan structure (docs/guide/planning-workflow.md): the registry, the plan and the records index
# agree. Structural only; product judgment stays with the reviewer.
plan_problems="$(python3 -I - "$repo_root" <<'PYPLAN'
import os, re, sys
root = sys.argv[1]
read = lambda *p: open(os.path.join(root, *p), encoding="ascii").read()
bad = []
registry = []
for num, cap, status, impl in re.findall(r"^\| (\d+) \| `([a-z0-9-]+)` \| (\w+) \| (.*) \|$", read("docs", "design", "spec.md"), re.M):
    registry.append(cap)
    if status not in ("planned", "shipped"):
        bad.append("registry: %s has status %s" % (cap, status))
    if status == "shipped" and "](" not in impl:
        bad.append("registry: shipped %s links no current-state page" % cap)
if not registry:
    bad.append("registry: no capability rows in docs/design/spec.md")
lanes = {"Agent Implementation Tasks": ("CLEAR", "RUN NEEDED"),
         "Human-Assisted Tasks": ("BLOCKED BY HUMAN", "HUMAN-GATED")}
fields = ("Serves", "Agent status", "Dependencies", "Outcome", "Scope boundary", "Execution path",
          "Acceptance gates", "Documentation target")
text = re.sub(r"```.*?```", "", read("docs", "impl", "plan.md"), flags=re.S)
tasks, lane, group = [], None, None
for line in text.splitlines():
    if line.startswith("## "):
        lane, group = line[3:], None
        if lane not in lanes:
            bad.append("plan: unknown lane '%s'" % lane)
    elif line.startswith("### "):
        m = re.search(r" -- `([a-z0-9-]+)`$", line)
        group = m.group(1) if m else None
        if group not in registry:
            bad.append("plan: group '%s' is not a registered capability" % line[4:])
    elif line.startswith("#### "):
        tid = line[5:]
        tasks.append({"id": re.sub(r" \(optional\)$", "", tid), "opt": tid.endswith("(optional)"),
                      "lane": lane, "group": group, "f": {}})
    elif tasks and re.match(r"- [A-Z][a-z ]+: ", line):
        k, v = line[2:].split(": ", 1)
        tasks[-1]["f"][k] = v
ids = [t["id"] for t in tasks]
for t in tasks:
    tid, f = t["id"], t["f"]
    if ids.count(tid) > 1:
        bad.append("plan: task id %s repeats" % tid)
    for k in fields:
        if not f.get(k):
            bad.append("plan: %s lacks '%s'" % (tid, k))
    served = re.match(r"`([a-z0-9-]+)`", f.get("Serves", ""))
    if not served or served.group(1) != t["group"]:
        bad.append("plan: %s does not serve its group %s" % (tid, t["group"]))
    if t["lane"] in lanes and f.get("Agent status") not in lanes[t["lane"]]:
        bad.append("plan: %s has status '%s' in %s" % (tid, f.get("Agent status"), t["lane"]))
    for req in re.findall(r"`([a-z0-9-]+)`", f.get("Requires", "")):
        if req not in ids or req == tid:
            bad.append("plan: %s requires %s, which is not another open task" % (tid, req))
for name in lanes:
    order = [registry.index(t["group"]) for t in tasks if t["lane"] == name and t["group"] in registry]
    if order != sorted(order):
        bad.append("plan: groups of %s do not follow registry order" % name)
    for a, b in zip(tasks, tasks[1:]):
        if a["lane"] == b["lane"] == name and a["group"] == b["group"] and a["opt"] and not b["opt"]:
            bad.append("plan: optional %s comes before required %s" % (a["id"], b["id"]))
records = sorted(f for f in os.listdir(os.path.join(root, "docs", "impl", "records")) if re.match(r"\d{4}-", f))
index = read("docs", "impl", "records", "README.md")
for f in records:
    if "](%s)" % f not in index:
        bad.append("records: %s is not in the index" % f)
want = "%04d" % (int(records[-1][:4]) + 1 if records else 1)
if "Next unused sequence is `%s`." % want not in index:
    bad.append("records: the index must say: Next unused sequence is `%s`." % want)
print("\n".join(bad))
PYPLAN
)"
if [ -z "$plan_problems" ]; then
  ok "specification registry, plan tasks and records index agree"
else
  ko "plan structure:"
  show "$plan_problems"
fi

finish
