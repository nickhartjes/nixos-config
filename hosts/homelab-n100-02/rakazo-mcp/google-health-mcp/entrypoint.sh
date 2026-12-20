#!/bin/sh
# Seeds google-health-mcp's token file once, then serves it over Streamable HTTP.
#
# google-health-mcp keeps tokens in ~/.google-health-mcp/tokens.json and
# rewrites it on refresh. The env file only carries GOOGLE_HEALTH_SEED_REFRESH_TOKEN,
# used here when the volume has no token file yet. It is written as already
# expired, so the first call refreshes it. To reconnect, delete the volume and seed again.
set -eu

tok="$HOME/.google-health-mcp/tokens.json"

: "${GOOGLE_HEALTH_CLIENT_ID:?missing from the env file}"
: "${GOOGLE_HEALTH_CLIENT_SECRET:?missing from the env file}"
: "${SUPERGATEWAY_API_KEY:?missing from the env file}"

if [ ! -s "$tok" ]; then
  : "${GOOGLE_HEALTH_SEED_REFRESH_TOKEN:?no $tok yet and no seed token in the env file}"
  echo "google-health-mcp: seeding $tok from GOOGLE_HEALTH_SEED_REFRESH_TOKEN" >&2
  TOK="$tok" node -e '
    const fs = require("node:fs");
    fs.writeFileSync(process.env.TOK, JSON.stringify({
      access_token: "seed",
      refresh_token: process.env.GOOGLE_HEALTH_SEED_REFRESH_TOKEN,
      token_type: "Bearer",
      expires_at: 1,
    }, null, 2), { mode: 0o600 });
  '
fi

unset GOOGLE_HEALTH_SEED_REFRESH_TOKEN

# Only read tools are exposed; supergateway refuses every other tool without
# reaching the server. Left out on purpose:
#   google_health_get_auth_url, google_health_exchange_code  (sign-in flow; seeded instead)
#   google_health_revoke_access                              (revokes the Google grant)
#   google_health_profile_update                             (writes a local profile file)
#   google_health_demo                                       (fake sample data)
# The token only carries *.readonly scopes, so Google refuses writes anyway.
# Logging is off: at info, supergateway logs every request and reply, which is
# your health data. Set SUPERGATEWAY_LOG_LEVEL=info in compose to debug.
exec supergateway \
  --stdio "google-health-mcp-unofficial" \
  --outputTransport streamableHttp \
  --streamableHttpPath /mcp \
  --stateful \
  --port 8000 \
  --healthEndpoint /healthz \
  --logLevel "${SUPERGATEWAY_LOG_LEVEL:-none}" \
  --tools google_health_agent_manifest \
  --tools google_health_cache_status \
  --tools google_health_capabilities \
  --tools google_health_connection_status \
  --tools google_health_daily_rollup \
  --tools google_health_daily_summary \
  --tools google_health_data_inventory \
  --tools google_health_data_type_coverage \
  --tools google_health_get_identity \
  --tools google_health_get_profile \
  --tools google_health_get_settings \
  --tools google_health_list_data_points \
  --tools google_health_list_data_types \
  --tools google_health_onboarding \
  --tools google_health_privacy_audit \
  --tools google_health_profile_get \
  --tools google_health_quickstart \
  --tools google_health_reconcile_data_points \
  --tools google_health_rollup \
  --tools google_health_weekly_summary \
  --tools google_health_wellness_context
