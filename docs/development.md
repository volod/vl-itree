# Development

Back to the [README](../README.md).

## Development mode

```bash
make check-dev  # validate the development configuration
make up-dev     # start the development stack
```

Both targets skip the password checks and print a warning. They force
`INVENTREE_BIND_ADDR` to `127.0.0.1` (`ITREE_LOOPBACK_ADDR`) and replace a
non-loopback `INVENTREE_SITE_URL` with `http://localhost:<INVENTREE_HTTP_PORT>`.
Development mode uses the same data directory as a normal start in the same
checkout. Use it only for local testing.

A development stack beside another instance on the same host needs its own
checkout or copy with its own `.env`: a free set of ports and, for a second
stack, an `ITREE_INSTANCE` name
([configuration.md](configuration.md#instances)).

## Changing the scripts

- Constants go to `scripts/lib/config.sh`, defaults of owner settings to
  `docker/defaults.env`; nothing else repeats them
  ([configuration.md](configuration.md#where-a-value-lives)).
- New targets go to the `make/*.mk` file of their section, with a `## text`
  description for `make help`.
- Run `make ci` before a change is done ([testing.md](testing.md)).
