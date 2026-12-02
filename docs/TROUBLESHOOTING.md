# Troubleshooting

| Symptom | What to do |
|---|---|
| "Docker is not installed" | Install Docker Desktop (Windows/macOS) or Docker Engine (Linux) and re-run. |
| "Docker is installed but not running" | Start Docker Desktop and wait until it says it is running. Linux: `sudo systemctl start docker`. |
| "your user can't use it" (Linux) | `sudo usermod -aG docker $USER`, then log out and back in. |
| "Docker Compose v2 is missing / too old" | Update Docker Desktop. Linux: install the `docker-compose-plugin` package. |
| "Windows containers" message | Docker Desktop tray icon → *Switch to Linux containers*. |
| "Port N is already in use" | Pick another with `--port` / `-Port`. |
| "Registry sign-in failed" | Check the user name and token with Tecverse; the token may have expired or been revoked. |
| "could not pull <version>" | The version number is wrong, or the registry sign-in expired: `docker login ghcr.io`. |
| Page doesn't open | `./kuber.sh status`; then `./kuber.sh logs`. First start takes up to a minute. |
| Licence message in Kuber | Settings → License: is the key entered? The machine must reach `license.tecverse.tech`. |
| AI / GST test fails | The machine must reach `connect.tecverse.tech` on port 443. |
| PowerShell: "running scripts is disabled" | Run once: `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`, or use the `irm … \| iex` command. |

For anything else send Tecverse the output of `./kuber.sh status` and `./kuber.sh logs` (last 100 lines) and your Kuber version. **Never send the `.env` file.**
