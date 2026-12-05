# Maintainers (Tecverse)

## Release flow

1. Kuber releases a version (`kuber-gst-platform` tag `vX.Y.Z`; see its `docs/RELEASE-AND-DEPLOYMENT.md`). The image `ghcr.io/kartik240803/kuber-gst-platform:X.Y.Z` is built by that repo's pipeline.
2. The same pipeline then writes the number into [`VERSION`](../VERSION) on `main` (final tags only, never backwards). New installs default to it; existing installs are offered it. It needs the app repo secret `INSTALLER_REPO_TOKEN` (this repo only, Contents: read and write). **If the release needs compose or `.env` changes here, merge them before tagging.** To withdraw a release, put the previous number back by hand.
3. Tag this repo (`installer-vN`) only when the **scripts** change; they are independent of the Kuber version.

`VERSION` must only ever point at a **final** release, never an `-rcN`.

## Changing the compose file

`compose/docker-compose.yml` is the only compose file customers get. Its `backend` service must stay in step with what the app needs (new required environment variables → add them here **and** to the `.env` the installers write, **and** to `kuber.sh`'s `check_env` if mandatory). The Kuber repo's `deploy/customer` is the older copy; this repo is now the source.

## Registry access

Images are private. Create one read-only token per customer (GitHub → a dedicated machine user or fine-grained token with `read:packages`), so one can be revoked alone. Record who has which in the vault, never the token.

## Hosting the scripts

The `curl | sh` / `irm | iex` one-liners need the scripts reachable without authentication: this repo can be public (it holds no secrets and no application code), or the scripts can be mirrored to `https://get.tecverse.tech/…` and `KUBER_INSTALLER_BASE` defaulted there. While private, send customers the zip.

## CI

`shellcheck` on the shell scripts, PSScriptAnalyzer on the PowerShell, and a smoke test of `install.sh --check`. Run `tests/smoke.sh` locally.
