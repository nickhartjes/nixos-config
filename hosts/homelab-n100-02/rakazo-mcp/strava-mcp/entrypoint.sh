#!/bin/sh
# Seeds strava-mcp's token file once, then serves it over Streamable HTTP.
#
# strava-mcp keeps tokens in ~/.config/strava-mcp/config.json and rewrites it on
# every refresh, but environment variables win over that file. So tokens must
# never be in the environment: a restart would bring back a stale refresh token.
# The env file only carries STRAVA_SEED_REFRESH_TOKEN, used here when the
# volume has no config yet. To reconnect, delete the volume and seed again.
set -eu

cfg_dir="$HOME/.config/strava-mcp"
cfg="$cfg_dir/config.json"

: "${STRAVA_CLIENT_ID:?missing from the env file}"
: "${STRAVA_CLIENT_SECRET:?missing from the env file}"
: "${SUPERGATEWAY_API_KEY:?missing from the env file}"

if [ ! -s "$cfg" ]; then
  : "${STRAVA_SEED_REFRESH_TOKEN:?no $cfg yet and no seed token in the env file}"
  echo "strava-mcp: seeding $cfg from STRAVA_SEED_REFRESH_TOKEN" >&2
  mkdir -p "$cfg_dir"
  chmod 700 "$cfg_dir"
  # Exchange the seed for a real access token, so the first call needs no 401 retry.
  CFG="$cfg" node --input-type=module -e '
    const r = await fetch("https://www.strava.com/oauth/token", {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({
        client_id: process.env.STRAVA_CLIENT_ID,
        client_secret: process.env.STRAVA_CLIENT_SECRET,
        refresh_token: process.env.STRAVA_SEED_REFRESH_TOKEN,
        grant_type: "refresh_token",
      }),
    });
    if (!r.ok) { console.error(`strava-mcp: seed refresh failed: HTTP ${r.status}`); process.exit(1); }
    const t = await r.json();
    const fs = await import("node:fs");
    fs.writeFileSync(process.env.CFG, JSON.stringify({
      clientId: process.env.STRAVA_CLIENT_ID,
      clientSecret: process.env.STRAVA_CLIENT_SECRET,
      accessToken: t.access_token,
      refreshToken: t.refresh_token,
      expiresAt: t.expires_at,
    }, null, 2), { mode: 0o600 });
    console.error(`strava-mcp: seeded, scopes as granted at authorization`);
  '
fi

unset STRAVA_SEED_REFRESH_TOKEN STRAVA_ACCESS_TOKEN STRAVA_REFRESH_TOKEN

# Only read tools are exposed; supergateway refuses every other tool without
# reaching the server. Left out on purpose:
#   connect-strava, disconnect-strava    (local browser sign-in / wipes the tokens)
#   star-segment, update-athlete-weight  (write to Strava; the token lacks profile:write anyway)
#   export-route-gpx, export-route-tcx   (write files into the container)
# Adding a tool here is the switch for allowing more.
# Logging is off: at info, supergateway logs every request and reply, which is
# your activity data. Set SUPERGATEWAY_LOG_LEVEL=info in compose to debug.
exec supergateway \
  --stdio "strava-mcp-server" \
  --outputTransport streamableHttp \
  --streamableHttpPath /mcp \
  --stateful \
  --port 8000 \
  --healthEndpoint /healthz \
  --logLevel "${SUPERGATEWAY_LOG_LEVEL:-none}" \
  --tools check-strava-connection \
  --tools explore-segments \
  --tools get-activity-comments \
  --tools get-activity-details \
  --tools get-activity-kudoers \
  --tools get-activity-laps \
  --tools get-activity-photos \
  --tools get-activity-streams \
  --tools get-all-activities \
  --tools get-athlete-profile \
  --tools get-athlete-shoes \
  --tools get-athlete-stats \
  --tools get-athlete-zones \
  --tools get-gear \
  --tools get-recent-activities \
  --tools get-route \
  --tools get-segment \
  --tools get-segment-effort \
  --tools get-segment-leaderboard \
  --tools get-server-version \
  --tools list-athlete-clubs \
  --tools list-athlete-routes \
  --tools list-segment-efforts \
  --tools list-starred-segments
