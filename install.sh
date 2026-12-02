#!/bin/sh
# Kuber installer for Linux and macOS.
#
#   curl -fsSL https://raw.githubusercontent.com/Kartik240803/kuber-installer/main/install.sh | sh
#   or:  ./install.sh [--check] [--dir DIR] [--port N] [--version X.Y.Z] [--lan] [--yes]
#
# Checks Docker and Docker Compose, asks for what it needs, writes the settings
# with fresh random secrets, signs in to the image registry and starts Kuber.
# No source code is downloaded - Kuber runs from a prebuilt image.
set -eu

BASE="${KUBER_INSTALLER_BASE:-https://raw.githubusercontent.com/Kartik240803/kuber-installer/main}"
REGISTRY="${KUBER_REGISTRY:-ghcr.io}"
LICENSE_SERVER_URL_DEFAULT="https://license.tecverse.tech"
GATEWAY_URL_DEFAULT="https://connect.tecverse.tech"

CHECK_ONLY=0; ASSUME_YES=0; DIR=""; PORT=""; VERSION=""; LAN=0
while [ $# -gt 0 ]; do
  case "$1" in
    --check) CHECK_ONLY=1 ;;
    --yes|-y) ASSUME_YES=1 ;;
    --lan) LAN=1 ;;
    --dir) DIR="$2"; shift ;;
    --port) PORT="$2"; shift ;;
    --version) VERSION="$2"; shift ;;
    -h|--help) sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
  shift
done

if [ -t 1 ]; then B="$(printf '\033[1m')"; R="$(printf '\033[31m')"; G="$(printf '\033[32m')"; Y="$(printf '\033[33m')"; N="$(printf '\033[0m')"; else B=""; R=""; G=""; Y=""; N=""; fi
say()  { printf '%s\n' "$*"; }
ok()   { printf '%s[ok]%s %s\n' "$G" "$N" "$*"; }
warn() { printf '%s[!]%s %s\n' "$Y" "$N" "$*" >&2; }
die()  { printf '%s[x]%s %s\n' "$R" "$N" "$*" >&2; exit 1; }

# Prompts read from the terminal even when the script itself is piped in.
TTY=/dev/tty
[ -r "$TTY" ] || TTY=""
ask() { # ask "Question" "default" -> sets REPLY
  if [ "$ASSUME_YES" = 1 ] || [ -z "$TTY" ]; then REPLY="$2"; return; fi
  printf '%s [%s]: ' "$1" "$2" > "$TTY"; IFS= read -r REPLY < "$TTY" || REPLY=""
  [ -n "$REPLY" ] || REPLY="$2"
}
ask_secret() { # hidden input
  if [ -z "$TTY" ]; then die "$1 is needed, but there is no terminal to ask on. Set $2 in the environment."; fi
  printf '%s: ' "$1" > "$TTY"; stty -echo < "$TTY" 2>/dev/null || true
  IFS= read -r REPLY < "$TTY" || REPLY=""; stty echo < "$TTY" 2>/dev/null || true; printf '\n' > "$TTY"
}
yesno() { # yesno "Question" default(y|n)
  if [ "$ASSUME_YES" = 1 ]; then [ "$2" = y ]; return; fi
  ask "$1 (y/n)" "$2"; case "$REPLY" in y|Y|yes|YES) return 0 ;; *) return 1 ;; esac
}

say "${B}Kuber installer${N}"
say ""

# ---- 1. system -------------------------------------------------------------
OS="$(uname -s)"
case "$OS" in
  Linux) ok "Linux ($(uname -m))" ;;
  Darwin) ok "macOS ($(uname -m))" ;;
  *) die "This script is for Linux and macOS. On Windows use install.ps1 (PowerShell)." ;;
esac
case "$(uname -m)" in x86_64|amd64|aarch64|arm64) ;; *) die "Unsupported CPU: $(uname -m). Kuber supports x86-64 and ARM64." ;; esac
command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1 || die "curl (or wget) is needed to download files."

# ---- 2. docker -------------------------------------------------------------
if ! command -v docker >/dev/null 2>&1; then
  warn "Docker is not installed."
  if [ "$OS" = Linux ]; then
    say "Docker's official installer (https://get.docker.com) can set it up; it needs root and changes this machine."
    if [ "$CHECK_ONLY" = 0 ] && yesno "Install Docker now?" n; then
      SUDO=""
      if [ "$(id -u)" != 0 ]; then
        command -v sudo >/dev/null 2>&1 || die "Run as root or install sudo."
        SUDO="sudo"
      fi
      curl -fsSL https://get.docker.com | $SUDO sh
      if [ -n "$SUDO" ] && $SUDO usermod -aG docker "$(id -un)" 2>/dev/null; then
        warn "Added you to the 'docker' group - log out and in again, then re-run this installer."
      fi
    else
      die "Install Docker (https://docs.docker.com/engine/install/) and run this installer again."
    fi
  else
    if command -v brew >/dev/null 2>&1 && [ "$CHECK_ONLY" = 0 ] && yesno "Install Docker Desktop with Homebrew?" n; then
      brew install --cask docker
      die "Open the Docker app once, wait until it says it is running, then run this installer again."
    fi
    die "Install Docker Desktop for Mac (https://www.docker.com/products/docker-desktop/), start it, then run this installer again."
  fi
fi
ok "Docker found: $(docker --version 2>/dev/null | head -1)"

if ! docker info >/dev/null 2>&1; then
  if docker info 2>&1 | grep -qi "permission denied"; then
    die "Docker is installed but your user can't use it. Run: sudo usermod -aG docker \$USER   then log out and in again (or run this installer with sudo)."
  fi
  if [ "$OS" = Darwin ]; then die "Docker is installed but not running. Open the Docker app, wait until it is running, then try again."; fi
  die "Docker is installed but not running. Try: sudo systemctl start docker"
fi
ok "Docker is running"

if ! docker compose version >/dev/null 2>&1; then
  die "Docker Compose v2 is missing ('docker compose'). Linux: install the docker-compose-plugin package (https://docs.docker.com/compose/install/linux/). Docker Desktop includes it."
fi
CV="$(docker compose version --short 2>/dev/null | sed 's/^v//')"
CMAJ="${CV%%.*}"; CREST="${CV#*.}"; CMIN="${CREST%%.*}"
if [ "${CMAJ:-0}" -lt 2 ] 2>/dev/null || { [ "${CMAJ:-0}" = 2 ] && [ "${CMIN:-0}" -lt 17 ]; }; then
  die "Docker Compose $CV is too old; 2.17 or newer is needed (for health-check waiting). Update Docker."
fi
ok "Docker Compose $CV"

# ---- 3. questions ----------------------------------------------------------
[ -n "$DIR" ] || { ask "Install folder" "$HOME/kuber"; DIR="$REPLY"; }
case "$DIR" in "~"*) DIR="$HOME${DIR#"~"}" ;; esac
if [ -f "$DIR/.env" ]; then
  die "$DIR already contains a Kuber install. To change versions use: cd $DIR && ./kuber.sh upgrade <version>"
fi
free_kb="$(df -Pk "$(dirname "$DIR")" 2>/dev/null | awk 'NR==2{print $4}')"
if [ -n "${free_kb:-}" ] && [ "$free_kb" -lt 10485760 ] 2>/dev/null; then warn "Less than 10 GB free where $DIR will live; invoices and backups need room."; fi

[ -n "$PORT" ] || { ask "Port to open Kuber on" "8010"; PORT="$REPLY"; }
case "$PORT" in ''|*[!0-9]*) die "Port must be a number" ;; esac
if command -v nc >/dev/null 2>&1 && nc -z 127.0.0.1 "$PORT" >/dev/null 2>&1; then die "Port $PORT is already in use. Choose another with --port."; fi

BIND="127.0.0.1"
if [ "$LAN" = 1 ] || { [ "$ASSUME_YES" = 0 ] && yesno "Should other computers on your network be able to open Kuber? (No = only this computer)" n; }; then
  BIND="0.0.0.0"; warn "Kuber will accept connections from your network over plain http. Put it behind HTTPS before real use (docs/INSTALL.md)."
fi

if [ -z "$VERSION" ]; then
  if [ -f "$(dirname "$0")/VERSION" ]; then VERSION="$(tr -d ' \n\r' < "$(dirname "$0")/VERSION")"
  else VERSION="$(curl -fsSL "$BASE/VERSION" 2>/dev/null | tr -d ' \n\r')"; fi
  [ -n "$VERSION" ] || die "Could not determine the latest version. Pass --version X.Y.Z"
  ask "Kuber version" "$VERSION"; VERSION="$REPLY"
fi
VERSION="${VERSION#v}"
case "$VERSION" in *[!A-Za-z0-9._-]*) die "bad version '$VERSION'" ;; esac

REG_USER="${KUBER_REGISTRY_USER:-}"; REG_TOKEN="${KUBER_REGISTRY_TOKEN:-}"
if [ "$CHECK_ONLY" = 0 ]; then
  say ""; say "Tecverse gives you a registry user name and access token that allow downloading the Kuber image."
  [ -n "$REG_USER" ] || { ask "Registry user name" ""; REG_USER="$REPLY"; }
  [ -n "$REG_USER" ] || die "A registry user name is needed."
  [ -n "$REG_TOKEN" ] || { ask_secret "Registry access token (hidden)" KUBER_REGISTRY_TOKEN; REG_TOKEN="$REPLY"; }
  [ -n "$REG_TOKEN" ] || die "A registry token is needed."
fi

SMTP_HOST=""; SMTP_PORT="587"; SMTP_USER=""; SMTP_PASSWORD=""; SMTP_FROM=""
if [ "$CHECK_ONLY" = 0 ] && [ "$ASSUME_YES" = 0 ] && yesno "Set up outgoing email now (password resets, reminders)? You can do it later." n; then
  ask "SMTP host" ""; SMTP_HOST="$REPLY"; ask "SMTP port" "587"; SMTP_PORT="$REPLY"
  ask "SMTP user" ""; SMTP_USER="$REPLY"; ask_secret "SMTP password (hidden)" SMTP_PASSWORD; SMTP_PASSWORD="$REPLY"
  ask "Send mail from" "$SMTP_USER"; SMTP_FROM="$REPLY"
  case "$SMTP_PASSWORD$SMTP_USER$SMTP_HOST$SMTP_FROM" in *"'"*) die "Single quotes aren't supported in these values; set them in .env afterwards." ;; esac
fi

if [ "$CHECK_ONLY" = 1 ]; then
  ok "All checks passed. Nothing was installed (--check)."; exit 0
fi

say ""; say "${B}Summary${N}"
say "  Folder:   $DIR"; say "  Version:  $VERSION"; say "  Address:  http://localhost:$PORT  ($([ "$BIND" = 0.0.0.0 ] && echo 'open to your network' || echo 'this computer only'))"
say "  Email:    $([ -n "$SMTP_HOST" ] && echo "$SMTP_HOST" || echo 'not set up')"
yesno "Install now?" y || die "Cancelled."

# ---- 4. install ------------------------------------------------------------
fetch() { # fetch <name> <dest>
  here="$(cd "$(dirname "$0")" 2>/dev/null && pwd || true)"
  if [ -n "$here" ] && [ -f "$here/$1" ]; then cp "$here/$1" "$2"
  elif command -v curl >/dev/null 2>&1; then curl -fsSL "$BASE/$1" -o "$2" || die "Could not download $1 from $BASE"
  else wget -q "$BASE/$1" -O "$2" || die "Could not download $1 from $BASE"; fi
}
secret() { if command -v openssl >/dev/null 2>&1; then openssl rand -hex 32; else od -An -N32 -tx1 /dev/urandom | tr -d ' \n'; fi; }

umask 077
mkdir -p "$DIR/data"
fetch compose/docker-compose.yml "$DIR/docker-compose.yml"
fetch kuber.sh "$DIR/kuber.sh"; chmod 755 "$DIR/kuber.sh"
cat > "$DIR/.env" <<EOF
# Kuber settings - written by the installer. Keep a copy off this machine:
# SECRETS_ENCRYPTION_KEY can't be recovered if lost.
KUBER_VERSION=$VERSION
KUBER_BIND=$BIND
KUBER_PORT=$PORT

POSTGRES_PASSWORD=$(secret)
JWT_SECRET=$(secret)
SECRETS_ENCRYPTION_KEY=$(secret)

LICENSE_SERVER_URL=${KUBER_LICENSE_SERVER_URL:-$LICENSE_SERVER_URL_DEFAULT}
AI_VIA_GATEWAY=true
GATEWAY_URL=${KUBER_GATEWAY_URL:-$GATEWAY_URL_DEFAULT}
GST_APIS_VIA_GATEWAY=true
GSTIN_AUTO_LOOKUP=true

SMTP_HOST='$SMTP_HOST'
SMTP_PORT='$SMTP_PORT'
SMTP_USER='$SMTP_USER'
SMTP_PASSWORD='$SMTP_PASSWORD'
SMTP_FROM_EMAIL='$SMTP_FROM'
EOF
chmod 600 "$DIR/.env"
ok "Settings written to $DIR/.env (random secrets generated)"

printf '%s' "$REG_TOKEN" | docker login "$REGISTRY" -u "$REG_USER" --password-stdin >/dev/null 2>&1 \
  || die "Registry sign-in failed. Check the user name and token with Tecverse."
ok "Signed in to $REGISTRY"

cd "$DIR"
./kuber.sh upgrade "$VERSION"

say ""
ok "Kuber $VERSION is running"
say ""
say "${B}Next${N}"
say "  1. Open http://localhost:$PORT and create the first Owner account (an authenticator app is required)."
say "  2. Settings > License: enter the licence key from Tecverse."
say "  3. Copy $DIR/.env somewhere safe, away from this machine. Back up $DIR/data regularly."
say "  Manage it with:  cd $DIR && ./kuber.sh status | upgrade <version> | rollback | backup | logs"
