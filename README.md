# Kuber installer

Installs [Kuber](https://tecverse.tech) on a customer's own computer or server from a prebuilt image. **No source code is downloaded or needed.** One script per platform checks Docker, asks a few questions, generates the secrets, and starts Kuber.

| Platform | Run |
|---|---|
| Linux, macOS | `curl -fsSL https://raw.githubusercontent.com/Kartik240803/kuber-installer/main/install.sh \| sh` |
| Windows (PowerShell) | `irm https://raw.githubusercontent.com/Kartik240803/kuber-installer/main/install.ps1 \| iex` |

Or download this repo as a zip and run `./install.sh` / `.\install.ps1`. Add `--check` (`-Check`) to only test whether the machine is ready.

You need from Tecverse: a **registry user name + access token** (to download the image) and a **licence key** (entered inside Kuber after install).

## What the installer does

1. Checks the OS, CPU, **Docker**, that Docker is **running**, and **Docker Compose v2** (offers to install Docker when it is missing).
2. Asks: install folder, port, who may open Kuber (this computer or your network), version, registry credentials. Email and other options are set later inside Kuber (Settings).
3. Writes `.env` with **freshly generated random secrets** (never reused, never sent anywhere), `docker-compose.yml`, and the `kuber` control script.
4. Signs in to the registry, takes a database backup, pulls the image, starts Kuber and waits until it is healthy.

Afterwards it prints what to do next. Nothing is installed outside the chosen folder except Docker itself, if you agreed to that.

## Day to day

```sh
./kuber.sh status                 # .\kuber.ps1 status on Windows
./kuber.sh upgrade 1.1.0          # verified backup, pull, migrate, health check; reverts itself if unhealthy
./kuber.sh rollback
./kuber.sh backup
./kuber.sh logs
```

## Documentation

- [docs/INSTALL.md](docs/INSTALL.md) - requirements, step by step, HTTPS for a real server, first start
- [docs/OPERATIONS.md](docs/OPERATIONS.md) - upgrades, rollback, backups and restore, uninstall
- [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md)
- [docs/MAINTAINERS.md](docs/MAINTAINERS.md) - for Tecverse: how this repo is released and kept in step with Kuber

## Security notes

- Secrets are generated on the customer's machine; `.env` is created readable by the owner only.
- Scripts contain no credentials. The registry token is read from a hidden prompt (or `KUBER_REGISTRY_TOKEN`) and handed to `docker login` over stdin.
- Read the script before piping it to a shell if you prefer: it is plain text, about 200 lines.
