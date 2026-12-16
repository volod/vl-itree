# Development

Back to the [README](../README.md).

## Development mode

```bash
bash run-itree.sh check --dev  # validate the development configuration
bash run-itree.sh up --dev     # start the development stack
```

Both commands skip the password checks and print a warning. They force
`INVENTREE_BIND_ADDR` to `127.0.0.1` (`ITREE_LOOPBACK_ADDR`) and replace a
non-loopback `INVENTREE_SITE_URL` with `http://localhost:<INVENTREE_HTTP_PORT>`.
Development mode uses the same `inventree-volume/` as a normal start in the
same checkout. Use `--dev` only for local testing.

## Testing

```bash
bash tests/test-launcher.sh  # offline, starts no containers
```

See [Testing](testing.md) for static checks and container integration tests.
