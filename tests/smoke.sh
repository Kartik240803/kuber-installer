#!/bin/sh
# Syntax and behaviour checks that need no Docker daemon.
set -eu
cd "$(dirname "$0")/.."
sh -n install.sh; sh -n kuber.sh
out="$(sh install.sh --help 2>&1)"; echo "$out" | grep -q "Kuber installer"
# Unknown option is rejected
if sh install.sh --nope >/dev/null 2>&1; then echo "expected failure for unknown option"; exit 1; fi
# Compose file is valid with the variables the installer writes
KUBER_VERSION=0.0.0 POSTGRES_PASSWORD=x JWT_SECRET=y SECRETS_ENCRYPTION_KEY=z LICENSE_SERVER_URL=https://x \
  docker compose -f compose/docker-compose.yml config -q
grep -q "KUBER_BIND" compose/docker-compose.yml
echo "smoke ok"
