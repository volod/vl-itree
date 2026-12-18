# Shared variables for the vl-itree make targets.
ITREE := bash "$(PROJECT_ROOT)/scripts/itree.sh"
BACKUP := bash "$(PROJECT_ROOT)/scripts/itree-backup.sh"

# Optional arguments of some targets (empty by default):
#   SERVICE  one Compose service for "make logs", for example inventree-server
#   CA_FILE  target of "make export-ca" (default ITREE_DATA_DIR/root-ca.crt), or
#            the CA that "make verify" trusts instead of the exported one
SERVICE ?=
CA_FILE ?=
