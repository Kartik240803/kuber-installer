#!/bin/sh
# Syntax and behaviour checks that need no Docker daemon.
set -eu
cd "$(dirname "$0")/.."
sh -n install.sh; sh -n kuber.sh
out="$(sh install.sh --help 2>&1)"; echo "$out" | grep -q "Kuber installer"
# Unknown option is rejected
if sh install.sh --nope >/dev/null 2>&1; then echo "expected failure for unknown option"; exit 1; fi
# Compose file is valid with the variables the installer writes
KUBER_VERSION=0.0.0 POSTGRES_PASSWORD=x SECRETS_ENCRYPTION_KEY=z \
  docker compose -f compose/docker-compose.yml config -q
grep -q "KUBER_BIND" compose/docker-compose.yml
# The minimal .env is five lines: no leftovers of the removed settings
for gone in AI_VIA_GATEWAY GST_APIS_VIA_GATEWAY GSP_ SMTP_ GSTIN_AUTO_LOOKUP; do
  if grep -q "$gone" compose/docker-compose.yml install.sh install.ps1; then echo "still mentions $gone"; exit 1; fi
done
# A generated .env needs exactly these keys
for key in KUBER_VERSION KUBER_PORT KUBER_BIND POSTGRES_PASSWORD SECRETS_ENCRYPTION_KEY; do
  grep -q "^$key=" install.sh || { echo "installer does not write $key"; exit 1; }
done
echo "smoke ok"
