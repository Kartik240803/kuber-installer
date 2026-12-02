# Installing Kuber

## 1. Requirements

| | |
|---|---|
| Computer | Windows 10/11 (64-bit), macOS 12+, or Linux (Ubuntu 22.04+ recommended). 2 CPU cores, 4 GB RAM, 10 GB free disk plus room for invoices and backups. x86-64 or ARM64 (Apple silicon is fine). |
| Docker | Docker Desktop (Windows, macOS) or Docker Engine (Linux), with **Compose v2.17+**. The installer checks this and can install Docker on Linux (and via winget/Homebrew) if you agree. Windows needs Docker Desktop in **Linux containers** mode (the default). |
| Network | Outbound HTTPS to `ghcr.io`, `license.tecverse.tech`, `connect.tecverse.tech`. |
| From Tecverse | Registry user name + access token; licence key. |

## 2. Install

Run the one-line command from the [README](../README.md) for your system, or download the repo and run the script. Check first, if you like:

```sh
./install.sh --check          # Windows: .\install.ps1 -Check
```

Questions you will be asked (press Enter for the default):

| Question | Notes |
|---|---|
| Install folder | `~/kuber` or `%USERPROFILE%\kuber`. Holds `.env`, `docker-compose.yml` and `data/`. |
| Port | Default 8010. |
| Other computers on your network? | **No** (default): only this computer can open Kuber at `http://localhost:PORT`. **Yes**: reachable on your LAN over plain http - use only on a trusted network, or put HTTPS in front (section 4). |
| Version | Defaults to the current release. |
| Registry user name, token | From Tecverse. The token is hidden as you type. |

### What the installer writes (`.env`)

Five lines, nothing else:

```
KUBER_VERSION=1.1.0        # which release runs
KUBER_PORT=8010
KUBER_BIND=127.0.0.1       # 0.0.0.0 only if you chose "other computers on my network"
POSTGRES_PASSWORD=...      # generated
SECRETS_ENCRYPTION_KEY=... # generated - keep a copy off this machine; it can't be recovered
```

Everything else is inside Kuber under **Settings**: email (SMTP), the Tecverse gateway address, the GSTIN
auto-lookup switch, session length. A session-signing secret is created by Kuber itself on first start.
Upgrading from 1.0.0 keeps your existing `.env`; extra lines in it are simply ignored.

Unattended install (all values from flags/environment):

```sh
KUBER_REGISTRY_USER=... KUBER_REGISTRY_TOKEN=... ./install.sh --yes --dir /opt/kuber --port 8010 --version 1.0.0
```

## 3. First start

1. Open `http://localhost:8010` and create the first **Owner** account; enrol an authenticator app (required).
2. **Settings → License**: enter the licence key from Tecverse.
3. **Settings → AI / GST** shows "provided by Tecverse"; use the test buttons.
4. **Copy `.env` somewhere safe and away from this machine.** The encryption key inside cannot be recovered; without it a restored backup cannot read saved credentials.

## 4. HTTPS for a real server

Kuber listens on `127.0.0.1:PORT` only (unless you chose the network option). On a server, put a reverse proxy in front that terminates HTTPS. nginx example:

```nginx
server {
    listen 443 ssl http2;
    server_name kuber.example.com;
    ssl_certificate     /etc/letsencrypt/live/kuber.example.com/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/kuber.example.com/privkey.pem;
    client_max_body_size 30m;
    location / {
        proxy_pass http://127.0.0.1:8010;
        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-Proto https;
        proxy_set_header X-Forwarded-For $remote_addr;   # replace, never append
    }
}
```

Apache, Caddy, or a Cloudflare tunnel work equally; whichever you use, make sure it sets `X-Forwarded-Proto https` and that the client address in `X-Forwarded-For` comes from your proxy, not from the visitor.

## 5. What is where

```
<install folder>/
  .env                 your settings and secrets (keep private, back up off-machine)
  docker-compose.yml   what runs
  kuber.sh / kuber.ps1 control script
  data/
    postgres/          the database
    uploads/           invoice files
    backups/           daily + pre-upgrade database backups
    identity/          this install's private key for the licence server
```
