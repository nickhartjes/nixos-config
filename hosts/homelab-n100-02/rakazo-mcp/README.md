# Rakazo MCP sidecars

Self-hosted MCP servers for the Rakazo bots, as a compose overlay next to
upstream's `docker-compose.images.yml`. `rakazo.nix` links this directory to
`~/rakazo/mcp` and decrypts the secrets to `~/rakazo/secrets/`.

Rakazo's MCP client runs in `api` and `worker`, so the sidecars join a network
(`mcp`) that only those two share. Bot computers can't reach them, and their
restricted egress is unchanged.

## Strava (`strava-mcp`)

[r-huijts/strava-mcp](https://github.com/r-huijts/strava-mcp) 1.5.0 only speaks
stdio, so [supergateway](https://github.com/supercorp-ai/supergateway) serves it
as Streamable HTTP at `http://strava-mcp:8000/mcp` and requires a bearer key.

Read-only on two levels:

- **The token** is minted with `read,activity:read_all,profile:read_all`. That
  leaves out the `profile:write` strava-mcp's own sign-in asks for.
- **supergateway's `--tools` list** (`strava-mcp/entrypoint.sh`) exposes only read
  tools. Every other tool is refused before it reaches the server.

Tokens: on first start, the entrypoint exchanges `STRAVA_SEED_REFRESH_TOKEN` and
writes `config.json` to the `strava-mcp-config` volume. strava-mcp then refreshes
on a 401 and saves rotated tokens there. Tokens are never in the environment,
because strava-mcp prefers environment variables over its file.

### First setup

1. **Strava API app.** At <https://www.strava.com/settings/api> (needs a Strava
   subscription), create an app with **Authorization Callback Domain** `localhost`.
   Note the Client ID and Client Secret.
2. **Authorize read-only** in a browser, as the Strava account:

   ```text
   https://www.strava.com/oauth/authorize?client_id=<ID>&response_type=code&redirect_uri=http://localhost/exchange_token&approval_prompt=force&scope=read,activity:read_all,profile:read_all
   ```

   The redirect page won't load. From its address bar, copy `code=...`, and check
   that `scope=` lists only what you granted (no `write`).
3. **Exchange the code** (it expires within minutes):

   ```bash
   curl -s -X POST https://www.strava.com/oauth/token \
     -d client_id=<ID> -d client_secret=<SECRET> -d code=<CODE> -d grant_type=authorization_code \
     | jq -r .refresh_token
   ```
4. **Create the secret**, then deploy:

   ```bash
   cd secrets && agenix -e homelab-n100-02/rakazo-strava-mcp.env.age
   # STRAVA_CLIENT_ID=<ID>
   # STRAVA_CLIENT_SECRET=<SECRET>
   # STRAVA_SEED_REFRESH_TOKEN=<refresh_token>
   # SUPERGATEWAY_API_KEY=<openssl rand -hex 32>
   just deploy homelab-n100-02
   ```

5. **Enable the overlay** in `~/rakazo/.env` on the host, then start it:

   ```bash
   COMPOSE_FILE=docker-compose.images.yml:mcp/compose.yml
   ```

   ```bash
   cd ~/rakazo && docker compose --env-file .env up -d --build
   docker compose --env-file .env logs strava-mcp
   ```

6. **Add it in Rakazo** (Settings → MCP servers): Streamable HTTP,
   `http://strava-mcp:8000/mcp`, auth **Bearer token** = `SUPERGATEWAY_API_KEY`.
   Assign it to the bot.

### Reconnect or change account

```bash
cd ~/rakazo && docker compose --env-file .env stop strava-mcp
docker compose --env-file .env rm -f strava-mcp
docker volume rm rakazo_strava-mcp-config
```

Then put a new seed token in the secret (steps 2 to 4) and start it again.

### Bumping

Change the versions in `strava-mcp/Dockerfile` and the image tag in `compose.yml`
together. Check the new release's tool list against `--tools` in `entrypoint.sh`:
a new read tool stays hidden until it is added there.

## Google Health / Fitbit (`google-health-mcp`)

[davidmosiah/google-health-mcp](https://github.com/davidmosiah/google-health-mcp)
0.8.0 (`google-health-mcp-unofficial` on npm), the server nanoclaw ran with `npx`.
Its own HTTP mode only binds loopback (it has no authentication), so supergateway
serves it at `http://google-health-mcp:8000/mcp` behind a bearer key, like Strava.

Read-only on two levels:

- **The token** only has `googlehealth.*.readonly` scopes.
- **supergateway's `--tools` list** (`google-health-mcp/entrypoint.sh`) leaves out the
  sign-in tools, `google_health_revoke_access`, `google_health_profile_update` and
  the demo tool.

The secret reuses nanoclaw's Google Cloud OAuth client and its refresh token, so
no new Google sign-in was needed. On first start the entrypoint writes an expired
`tokens.json` with that refresh token to the `google-health-mcp-config` volume,
and the server refreshes it on the first call.

Add it in Rakazo like Strava: **Manage MCP servers → Add server**, HTTP,
`http://google-health-mcp:8000/mcp`, Advanced → Access token =
`SUPERGATEWAY_API_KEY` from `~/rakazo/secrets/google-health-mcp.env`, All bots.

### Reconnect

If Google revokes the grant, reauthorize with the server's own CLI on a laptop
(`npx google-health-mcp-unofficial@0.8.0 auth`, with the same client ID/secret),
put the new refresh token in the secret as `GOOGLE_HEALTH_SEED_REFRESH_TOKEN`,
then delete the volume and start again:

```bash
cd ~/rakazo && docker compose --env-file .env rm -sf google-health-mcp
docker volume rm rakazo_google-health-mcp-config
docker compose --env-file .env up -d google-health-mcp
```
