# Development Guide

Setup, layout, development mode, how to change the scripts, releases and agent instructions.
Operator behavior is indexed under [current implementation](../impl/current.md).

Back to the [documentation index](../README.md).

## Setup

Install Docker with Compose v2.20 or newer, GNU make and bash; ShellCheck and python3 for
`make ci`; optionally `openssl`, and `curl` for `make verify`. Then:

```bash
make help   # targets by section
make ci     # the required gate; starts no container
```

## Layout

```text
Makefile, make/*.mk      entry points, one ##@ section per file (make help)
scripts/itree.sh         stack commands; scripts/itree-backup.sh: backups
scripts/lib/             shared shell code; constants only in config.sh
docker/                  Compose files, vendored Caddyfile, defaults.env, versions.env
tests/                   offline suites (tests/run.sh is the garbage guard)
.github/workflows/       CI: make ci on every pull request and push to main
docs/*.md                operator documentation (current state)
docs/design/             specification and capability registry
docs/guide/              contributor guides
docs/impl/               plan, current-state index, task records, closed research
docs/release-notes/      one file per release
AGENTS.md                rules for agents and contributors
```

## Development mode

```bash
make check-dev  # validate the development configuration
make up-dev     # start the development stack
make verify-dev # check its API and web UI over http://localhost:<port>
```

Both targets skip the password checks and print a warning. They force
`INVENTREE_BIND_ADDR` to `127.0.0.1` (`ITREE_LOOPBACK_ADDR`) and replace a
non-loopback `INVENTREE_SITE_URL` with `http://localhost:<INVENTREE_HTTP_PORT>`.
Development mode uses the same data directory as a normal start in the same
checkout. Like `up`, `up-dev` waits until the stack is healthy and then
collects the static files of the web UI
([configuration.md](../configuration.md#commands)). Use it only for local
testing.

A development stack beside another instance on the same host needs its own
checkout or copy with its own `.env`: a free set of ports and, for a second
stack, an `ITREE_INSTANCE` name
([configuration.md](../configuration.md#instances)).

## Changing the scripts

- Constants go to `scripts/lib/config.sh`, defaults of owner settings to
  `docker/defaults.env`; nothing else repeats them
  ([configuration.md](../configuration.md#where-a-value-lives)).
- New targets go to the `make/*.mk` file of their section, with a `## text`
  description for `make help`.
- A behavior change comes with a test; a bug fix with a regression case that fails without it
  ([testing.md](testing.md)).
- Container checks run on a throwaway instance only
  ([testing.md](testing.md#integration-checks-with-containers)).
- Run `make ci` before a change is done.

## Releases

Version numbers follow semantic versioning: a patch release fixes behavior without changing data,
settings or commands; a minor release adds; a major release changes the layout or commands.

1. Write `docs/release-notes/vX.Y.Z.md` (symptom, cause, fix, what the operator must do) and link
   it from the README documentation table; add an entry to [upgrade.md](../upgrade.md) when the
   operator must act.
2. `make ci` passes; for container-facing changes, record the throwaway-instance evidence in the
   task record.
3. The owner merges, tags `vX.Y.Z` on the merge commit and publishes the GitHub release with the
   notes. KN pins both the tag and the full commit SHA, and refuses a tag that moved.

Agents prepare steps 1 and 2 and report what is left; they never tag or publish.

## Agent instructions

[AGENTS.md](../../AGENTS.md) holds the shared rules; testable rules are enforced by `make ci` and
procedures live in these guides.

- Codex and Cursor read `AGENTS.md` directly.
- Claude Code imports it through `@AGENTS.md` in [CLAUDE.md](../../CLAUDE.md); `/memory` shows the
  loaded instructions.
- [GEMINI.md](../../GEMINI.md) points Gemini to `AGENTS.md`.

Keep the tool-specific files to routing only, so the rules exist once.
