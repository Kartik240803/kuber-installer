# Operating Kuber

All commands run in the install folder. Windows: `.\kuber.ps1` instead of `./kuber.sh`.

## Upgrade

Tecverse tells you when a version is ready.

```sh
./kuber.sh upgrade --check 1.1.0     # dry run, changes nothing
./kuber.sh upgrade 1.1.0
```

It (1) validates your settings, (2) takes a database backup and checks that it can be read, (3) downloads the new image **before** touching the running one, (4) switches and waits for Kuber to report healthy. If it does not become healthy, the script **returns to the previous version by itself**. Kuber restarts for about a minute; choose a quiet time. Your `.env` and `data/` are never modified by an upgrade.

## Roll back

```sh
./kuber.sh rollback
```

Goes back to the version that ran before the last upgrade. Releases only *add* to the database, so the older version keeps working with it and your data is kept. The upgrade records which database revision the old version expects (`data/.previous_revision`) and rollback restores it - without that, an older version refuses to start on a newer database. Rolling back needs the `kuber.sh` / `kuber.ps1` from this release or later: re-run the installer once to refresh them.

## Backups

| What | Where |
|---|---|
| Before every upgrade, and `./kuber.sh backup` | `data/backups/pre-migration/` |
| Daily (7 daily, 4 weekly, 6 monthly kept) | `data/backups/` |
| Invoice files | `data/uploads/` (**not** inside database dumps) |
| Install settings (version, port, database password, encryption key) | `.env` |
| Application settings (email, gateway address, sessions) | the database (inside Settings) |

Copy `data/backups/`, `data/uploads/` and `.env` **off this machine** regularly, or use Settings → Backup to Google Drive. A backup on the same disk does not survive a disk failure. Practise a restore on a spare machine.

## Restore

On the (new) machine, install the same version with the same `.env`, then:

```sh
docker compose stop backend
docker compose cp data/backups/pre-migration/<file>.dump postgres:/tmp/restore.dump
docker compose exec -T postgres dropdb   -U kuber kuber
docker compose exec -T postgres createdb -U kuber kuber
docker compose exec -T postgres pg_restore -U kuber -d kuber /tmp/restore.dump
docker compose up -d backend
```

Copy `data/uploads/` back as well.

## Uninstall

```sh
docker compose down            # stop; data is kept
# to delete everything, including all data:  docker compose down -v  and remove the folder
```

## Check health / logs

```sh
./kuber.sh status
./kuber.sh logs
```
