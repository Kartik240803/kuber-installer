#!/bin/sh
# Day-to-day control of a Kuber install (Linux and macOS).
#
#   ./kuber.sh upgrade <version>      back up, pull, migrate, start, verify (auto-rollback if unhealthy)
#   ./kuber.sh upgrade --check <ver>  validate settings, change nothing
#   ./kuber.sh rollback               return to the version that ran before the last upgrade
#   ./kuber.sh status                 containers, version, health
#   ./kuber.sh logs [service]         follow logs (default: backend)
#   ./kuber.sh backup                 verified database backup now
#   ./kuber.sh version
set -eu
cd "$(dirname "$0")"

die() { echo "ERROR: $*" >&2; exit 1; }

[ -f .env ] || die "missing .env - run the installer first"
command -v docker >/dev/null 2>&1 || die "docker not found"
docker compose version >/dev/null 2>&1 || die "'docker compose' (v2) not found"

env_get() { sed -n "s/^$1=//p" .env | tail -1 | sed "s/^[\"']//; s/[\"']$//"; }
env_set() {
  umask 077
  { grep -v "^$1=" .env || true; echo "$1=$2"; } > .env.new && mv .env.new .env
}

check_env() {
  for key in POSTGRES_PASSWORD SECRETS_ENCRYPTION_KEY; do
    value="$(env_get "$key")"
    [ -n "$value" ] || die "$key is empty in .env"
    case "$value" in replace-with-*) die "$key still has its placeholder value in .env" ;; esac
  done
}

backup_db() { # $1 = label; prints the path
  umask 077
  mkdir -p data/backups/pre-migration
  out="data/backups/pre-migration/kuber-$(date -u +%Y%m%dT%H%M%SZ)-$1.dump"
  tmp="/tmp/kuber-backup-$$.dump"
  docker compose exec -T postgres pg_dump -U kuber -d kuber -Fc -f "$tmp" || { echo "pg_dump failed" >&2; return 1; }
  docker compose cp "postgres:$tmp" "$out" >/dev/null || { echo "could not copy the dump out" >&2; return 1; }
  docker compose exec -T postgres pg_restore -l "$tmp" >/dev/null || { rm -f "$out"; echo "dump did not validate" >&2; return 1; }
  docker compose exec -T postgres rm -f "$tmp" || true
  [ -s "$out" ] || { rm -f "$out"; echo "dump is empty" >&2; return 1; }
  echo "$out"
}

db_revision() {
  docker compose exec -T postgres psql -U kuber -d kuber -tAc "select version_num from alembic_version" 2>/dev/null | tr -d ' \r\n' | grep -E '^[0-9a-f]+$'
}

cmd_upgrade() {
  check_only=0
  if [ "${1:-}" = "--check" ]; then check_only=1; shift; fi
  version="${1:-}"
  [ -n "$version" ] || die "usage: ./kuber.sh upgrade [--check] <version>"
  version="${version#v}"
  case "$version" in *[!A-Za-z0-9._-]*) die "bad version '$version'" ;; esac
  check_env
  current="$(env_get KUBER_VERSION)"
  export KUBER_VERSION="$version"
  docker compose config --quiet || die "compose file did not validate"
  if [ "$check_only" = 1 ]; then
    echo "OK: settings are valid for $version (currently: ${current:-not installed}). Nothing was changed."
    return 0
  fi

  docker compose up -d --wait postgres
  backup="$(backup_db "to-$version")" || die "database backup failed - nothing was changed"
  echo "Backup verified: $backup"

  docker compose pull backend || die "could not pull $version (wrong version, or run 'docker login ghcr.io' again) - nothing was changed"

  if [ -n "$current" ] && [ "$current" != "$version" ]; then
    mkdir -p data; echo "$current" > data/.previous_version
    # The database revision the old version expects; restored on rollback
    # (newer versions only ever add to the database, so the old one still works).
    db_revision > data/.previous_revision || rm -f data/.previous_revision
  fi
  env_set KUBER_VERSION "$version"
  if docker compose up -d --wait backend backup; then
    echo "Kuber $version is running. Backup kept at $backup"
    return 0
  fi

  echo "Version $version did not become healthy." >&2
  if [ -n "$current" ]; then
    env_set KUBER_VERSION "$current"
    if docker compose up -d --wait backend backup; then
      echo "Returned to $current. Check: ./kuber.sh logs" >&2
    else
      echo "Could not restart $current either. Restore from $backup (docs/OPERATIONS.md)." >&2
    fi
  fi
  return 1
}

cmd_rollback() {
  [ -f data/.previous_version ] || die "no previous version recorded"
  prev="$(cat data/.previous_version)"
  echo "Rolling back to $prev. Your data is kept: releases only add to the database, so the older version still works."
  if [ -s data/.previous_revision ]; then
    rev="$(cat data/.previous_revision)"
    docker compose up -d --wait postgres
    docker compose exec -T postgres psql -U kuber -d kuber -v ON_ERROR_STOP=1 -c "update alembic_version set version_num='$rev'" >/dev/null \
      || die "could not reset the database revision - nothing was changed"
  fi
  env_set KUBER_VERSION "$prev"
  docker compose up -d --wait backend backup
  echo "Now running $prev"
}

cmd_status() {
  echo "Version: $(env_get KUBER_VERSION)"
  docker compose ps
  port="$(env_get KUBER_PORT)"; port="${port:-8010}"
  if command -v curl >/dev/null 2>&1; then
    if curl -fsS "http://127.0.0.1:$port/health" >/dev/null 2>&1; then echo "Health: OK (http://localhost:$port)"; else echo "Health: NOT responding on port $port"; fi
  fi
}

cmd_backup() {
  docker compose up -d --wait postgres
  out="$(backup_db manual)" || die "backup failed"
  echo "Backup verified: $out"
  echo "Copy it (and data/uploads and .env) somewhere off this machine."
}

case "${1:-help}" in
  upgrade) shift; cmd_upgrade "$@" ;;
  rollback) cmd_rollback ;;
  status) cmd_status ;;
  logs) shift; docker compose logs -f --tail 100 "${1:-backend}" ;;
  backup) cmd_backup ;;
  version) env_get KUBER_VERSION ;;
  *) sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//' ;;
esac
