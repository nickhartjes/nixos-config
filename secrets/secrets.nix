let
  # Systems
  framework-13 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPh1wLUOuMwH9tCGCRnEJ4lPqex1Ss2aaag6TKc/3hlD nick@hartj.es";
  framework-13-2 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILLBdQCyD8xsKKy5UIUfKS7l+Fl5RQ9yIMR3wGOfL90+ nick@hartj.es";
  homelab-um773-01 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFeRh4DdyxTgGmDYgAaYY8yT5M0MSbRz1yGPi4P/jzWS root@homelab-um773-01";
  homelab-n100-01 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAICEBZP0oSAqybarQjln6IZI9YsThTavLOK9V9qiim+K9 root@homelab-n100-01";
  hz-cloud-01 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIKSsHyxdNXSokBK5Z5cp1CfGVetfKcjl/L61va3dIs5O root@hz-cloud-01";
  homelab-n100-02 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDtWggZjgd5P93BkTrNUwaeyattrF4ZUgRvHC36fJNOF root@homelab-n100-02";
  # Pre-generated into ~/.local/state/homelab-5900x-01-extra and seeded by
  # `just install-homelab-5900x-01`.
  # Pre-generated into ~/.local/state/homelab-n100-03-extra and seeded by
  # `just install-homelab-n100-03`.
  homelab-n100-03 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDn8vi2GF0U9GqpV5Ku6QEMRC2xPDFfGd7WJmJUTXq11 root@homelab-n100-03";
  # Pre-generated into ~/.local/state/homelab-n100-04-extra and seeded by
  # `just install-homelab-n100-04`.
  homelab-n100-04 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIMl8Hx+PYZptuXOXc3IfoFo0fTphB+hIEzjqA+YvXqhA root@homelab-n100-04";
  homelab-5900x-01 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIEH5SkODiKmJGuN5TepvJkM0loDv0ZPPG2wRf7f/pYUD root@homelab-5900x-01";
  # WSL host (desktop): its SSH host key decrypts at activation (hosts/wsl-t3).
  wsl-t3 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAe8BPipVUetn1npXldrwEzBF5Z/VQJiq2VX3mgByP5S root@wsl-t3";

  # framework-13's SSH *host* key (/etc/ssh/ssh_host_ed25519_key.pub). This is
  # the identity agenix uses at activation time -- it lives on /, which is
  # mounted before activation runs. The framework-13/-2 keys above are nh's
  # *user* keys under /home, which is NOT mounted yet at that point (only
  # /persist and /var/log are neededForBoot, see hosts/framework-13/disko-config.nix),
  # so they can decrypt for `agenix -e` but never at boot.
  framework-13-host = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINF2qLIp0K5IhC75m7efjriiBqCrwrGFsq/tRC0NRJ3T root@framework-13";

  # macbook-utm (UTM desktop VM) SSH host key. Pre-generated into
  # ~/.local/state/macbook-utm-extra and seeded by `just install-macbook-utm`.
  # Gets only the GitHub SSH key and the GPG key (hosts/macbook-utm).
  macbook-utm = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIESA6PBBq9n32Q+O0hySN6gNsMVVuIwr1elEBxcTRRqt root@macbook-utm";

  systems = [framework-13-host];
  velomoSystems = [homelab-um773-01];
  nanoclawSystems = [homelab-n100-02];
  specdeckSystems = [hz-cloud-01];
  stagingSystems = [homelab-n100-01];
  ciSystems = [homelab-5900x-01];
  crawlerSystems = [homelab-n100-03];
  infraSystems = [homelab-n100-04];
in {
  # Grafana service-account token (export GRAFANA_SA_TOKEN=...) for the Velomo
  # prod observability stack's MCP. Decrypted on framework-13 to nh's home so
  # zsh can source it (see hosts/framework-13/secrets.nix + users/nh.nix).
  "framework-13/grafana-sa-token.age".publicKeys = [framework-13 framework-13-2] ++ systems;

  # Hevy API key (export HEVY_API_KEY=...) for the hevy MCP in the NH Obsidian
  # vault's .mcp.json. Same flow as the grafana token: decrypted to
  # ~/.config/hevy-mcp.env and sourced by zsh (users/nh.nix).
  "framework-13/hevy-api-key.age".publicKeys = [framework-13 framework-13-2] ++ systems;
  # Home Assistant long-lived access token (user "claude", not an admin) for
  # Claude Code's home-assistant MCP server (components/home-manager/application/ai/claude-code.nix).
  # Decrypted to nh's home on framework-13; a headersHelper reads it at connect time.
  "framework-13/ha-mcp-token.age".publicKeys = [framework-13 framework-13-2] ++ systems;
  # Home Assistant admin token for admin work over HA's API (renames,
  # integrations, automations). Kept out of the MCP server on purpose.
  "framework-13/ha-admin-token.age".publicKeys = [framework-13 framework-13-2] ++ systems;

  "nh/ssh-framework-13.age".publicKeys = [framework-13 framework-13-2 macbook-utm] ++ systems;
  "nh/ssh-framework-13.pub.age".publicKeys = [framework-13 framework-13-2 macbook-utm] ++ systems;
  "nh/gpg-private-key.age".publicKeys = [framework-13 framework-13-2 macbook-utm] ++ systems;
  "nh/gpg-public-key.age".publicKeys = [framework-13 framework-13-2 macbook-utm] ++ systems;
  # Second SSH identity for publishing (used per repo via core.sshCommand, not loaded into the agent).
  "nh/ssh-publish.age".publicKeys = [framework-13 framework-13-2] ++ systems;
  # git config included for repos under ~/publish/ (components/home-manager/development/git.nix).
  "nh/git-publish.age".publicKeys = [framework-13 framework-13-2] ++ systems;
  # OAuth desktop-client JSON for a video upload CLI.
  "nh/video-upload-client.age".publicKeys = [framework-13 framework-13-2 wsl-t3 homelab-5900x-01] ++ systems;
  # API key for a hosted text-to-speech service (read via a key file, never the environment of every shell).
  # Also decrypted on wsl-t3 and homelab-5900x-01 (the same PC), where the videos are voiced and rendered.
  "nh/tts-key.age".publicKeys = [framework-13 framework-13-2 wsl-t3 homelab-5900x-01] ++ systems;
  # Instagram API system-user token (posts the channel's Reels; never expires). wsl-t3 and homelab-5900x-01 use it.
  "nh/instagram-token.age".publicKeys = [framework-13 framework-13-2 wsl-t3 homelab-5900x-01];
  # GitHub Actions runner registration token for Dealdodo/velomo-rebuild on wsl-t3 (hosts/wsl-t3/github-runner.nix).
  # Consumed once on first registration; after that the runner persists its credentials. Re-generate via:
  #   gh api -X POST /repos/Dealdodo/velomo-rebuild/actions/runners/registration-token --jq .token
  "wsl-t3/velomo-rebuild-runner-token.age".publicKeys = [framework-13 framework-13-2 wsl-t3];
  # The same for the second velomo-rebuild runner on wsl-t3, velomo-rebuild-2 (hosts/wsl-t3/github-runner.nix).
  "wsl-t3/velomo-rebuild-2-runner-token.age".publicKeys = [framework-13 framework-13-2 wsl-t3];
  # GitHub Actions runner registration token for Dealdodo/velomo-scraper-rebuild on wsl-t3 (hosts/wsl-t3/github-runner.nix).
  # Consumed once on first registration; after that the runner persists its credentials. Re-generate via:
  #   gh api -X POST /repos/Dealdodo/velomo-scraper-rebuild/actions/runners/registration-token --jq .token
  "wsl-t3/velomo-scraper-rebuild-runner-token.age".publicKeys = [framework-13 framework-13-2 wsl-t3];

  "velomo-alpha/tailscale-authkey.age".publicKeys = [framework-13 framework-13-2] ++ velomoSystems;
  # Also homelab-n100-04: its doco-cd polls Dealdodo/infra for the support stacks (hosts/homelab-n100-04/support.nix).
  "velomo-alpha/doco-git-token.age".publicKeys = [framework-13 framework-13-2] ++ velomoSystems ++ infraSystems;
  # zot's Logto app (OpenID, the UI's "Sign in with Logto"): {"clientid", "clientsecret"}.
  "homelab-n100-04/zot-oidc-credentials.json.age".publicKeys = [framework-13 framework-13-2] ++ infraSystems;
  "velomo-alpha/zot-htpasswd.age".publicKeys = [framework-13 framework-13-2] ++ velomoSystems ++ infraSystems;
  "velomo-alpha/cloudflared-registry-token.env.age".publicKeys = [framework-13 framework-13-2] ++ velomoSystems;
  # Single public-ingress tunnel (reuses the registry tunnel token) feeding Caddy.
  "velomo-alpha/cloudflared-main-token.env.age".publicKeys = [framework-13 framework-13-2] ++ velomoSystems;
  # Authelia JWT/session/storage-encryption secrets for the auth stack.
  # Authelia file-backed user store (login + argon2id hash). Gitignored in the
  # scraper repo; shipped to the host via agenix so the auth stack can mount it.
  "velomo-alpha/scraper-app.env.age".publicKeys = [framework-13 framework-13-2] ++ velomoSystems;
  "velomo-alpha/doco-docker-config.json.age".publicKeys = [framework-13 framework-13-2] ++ velomoSystems;
  # Observability (LGTM) stack: dedicated RustFS root + scoped creds and the
  # Grafana break-glass admin password. Loaded by doco-cd via the
  # observability stack's env_files entry: the full stack on homelab-n100-04
  # (.doco-cd.support.yaml), the agent on homelab-um773-01 (.doco-cd.yaml).
  "velomo-alpha/observability.env.age".publicKeys = [framework-13 framework-13-2] ++ velomoSystems ++ infraSystems;
  # Slack incoming-webhook URL for Alertmanager (read via slack_api_url_file).
  # File contents are the bare URL; bind-mounted into the alertmanager container.
  # Also homelab-um773-01's pg-backup failure hook.
  "velomo-alpha/alertmanager-slack-url.age".publicKeys = [framework-13 framework-13-2] ++ velomoSystems ++ infraSystems;
  # healthchecks.io ping URL of the check velomo-catalog, for Alertmanager's Watchdog heartbeat (read via url_file).
  # File contents are the bare URL; bind-mounted into the alertmanager container.
  "velomo-alpha/healthchecks-ping-url.age".publicKeys = [framework-13 framework-13-2] ++ velomoSystems ++ infraSystems;

  # Self-hosted GitHub Actions runner registration token for the
  # Dealdodo/frontend repo. Consumed once on first registration; after
  # that the runner persists credentials. Re-generate via:
  #   gh api -X POST /repos/Dealdodo/frontend/actions/runners/registration-token --jq .token
  "velomo-alpha/frontend-runner-token.age".publicKeys = [framework-13 framework-13-2] ++ velomoSystems;

  # Build-time env for the frontend CI publish job. Contains ONLY PUBLIC_*
  # values that Vite bakes into the client bundle at build time
  # (PUBLIC_POSTHOG_KEY, PUBLIC_POSTHOG_HOST). The publish workflow sources
  # this file into $GITHUB_ENV so docker/build-push-action can pass them
  # as --build-arg. Runtime secrets live in frontend-app.env, NOT here.
  "velomo-alpha/frontend-build.env.age".publicKeys = [framework-13 framework-13-2] ++ velomoSystems;

  # Runtime env for the frontend stack (Astro app + Fider + Fider's Postgres).
  # Loaded via env_files in .doco-cd.yaml; doco-cd reads it from /run/agenix.
  # Contains:
  #   - App: DATABASE_URL (with the velomo_reader password), MEILI_HOST, MEILI_SEARCH_KEY
  #   - Catalog rebuild: CATALOG_DATABASE_URL (role frontend, database velomo; read only on CATALOG_READS=new)
  #   - Fider: FIDER_BASE_URL, FIDER_DB_PASSWORD, FIDER_JWT_SECRET,
  #     FIDER_EMAIL_NOREPLY, FIDER_SMTP_{HOST,PORT,USERNAME,PASSWORD,ENABLE_STARTTLS}
  #   - Auth (Astro-side): LOGTO_ISSUER, LOGTO_CLIENT_ID, LOGTO_CLIENT_SECRET,
  #     LOGTO_M2M_CLIENT_ID, LOGTO_M2M_CLIENT_SECRET, LOGTO_MGMT_API_URL,
  #     LOGTO_DB_URL, SESSION_SECRET, GOOGLE_CLIENT_ID/SECRET, GITHUB_CLIENT_ID/SECRET,
  #     DISCORD_WEBHOOK_URL
  "velomo-alpha/frontend-app.env.age".publicKeys = [framework-13 framework-13-2] ++ velomoSystems;

  # Runtime env for the Logto identity provider stack (logto, logto-db, oauth2-proxy).
  # Loaded via env_files in .doco-cd.yaml alongside frontend-app.env.
  # Contains: LOGTO_DB_PASSWORD, LOGTO_ENDPOINT, LOGTO_ADMIN_ENDPOINT,
  # OAUTH2_PROXY_{CLIENT_ID,CLIENT_SECRET,REDIRECT_URL,COOKIE_SECRET},
  # BACKUP_S3_{BUCKET,ENDPOINT,REGION,KEY,KEY_SECRET,URI_STYLE,VERIFY_TLS}
  # Create: cd secrets && agenix -e velomo-alpha/logto-app.env.age
  "velomo-alpha/logto-app.env.age".publicKeys = [framework-13 framework-13-2] ++ velomoSystems;

  # The new catalog's database passwords (velomo-rebuild docs/shadow-run.md, steps 2 and 3): the source the role
  # scripts run from on the host, and the values the per-stack files copy. Contents:
  #   CATALOG_{FLYWAY,APP,READER,MONITOR,DB_MONITOR,AGENT,PRODUCER,CRAWLER_RECORDS}_PASSWORD,
  #   CATALOG_SHOPS_DB_PASSWORD, DB_FRONTEND_PASSWORD (copied from scraper-app.env)
  "velomo-alpha/catalog-db-roles.env.age".publicKeys = [framework-13 framework-13-2] ++ velomoSystems;

  # The new catalog's per-stack files (velomo-rebuild docs/shadow-run.md, step 3), filled from catalog-db-roles.env by
  # scripts/velomo-catalog-secrets.sh, which never shows a value:
  #   catalog.env          the service: CATALOG_APP_PASSWORD, _SHOPS_DB_PASSWORD, _LOGIN_CLIENT_SECRET, _SIGN_IN_KEY,
  #                        _RAW_PAGES_{ACCESS,SECRET}_KEY, _MEDIA_{ACCESS,SECRET}_KEY
  #   catalog-migrate.env  the release's migration step: CATALOG_FLYWAY_PASSWORD
  #   catalog-seed.env     the production seed (step 8): DB URLs and users, passwords, image bucket and keys
  "velomo-alpha/catalog.env.age".publicKeys = [framework-13 framework-13-2] ++ velomoSystems;
  "velomo-alpha/catalog-migrate.env.age".publicKeys = [framework-13 framework-13-2] ++ velomoSystems;
  "velomo-alpha/catalog-seed.env.age".publicKeys = [framework-13 framework-13-2] ++ velomoSystems;
  "velomo-alpha/restore.env.age".publicKeys = [framework-13 framework-13-2] ++ velomoSystems;
  # GitHub Actions runner registration token for Dealdodo/velomo-rebuild on homelab-um773-01 (services/github-runner.nix),
  # for the release workflow's job labelled velomo-catalog-release. Consumed once on first registration. Create:
  #   gh api -X POST /repos/Dealdodo/velomo-rebuild/actions/runners/registration-token --jq .token
  "velomo-alpha/velomo-rebuild-runner-token.age".publicKeys = [framework-13 framework-13-2] ++ velomoSystems;
  # Vexelwall production (nickhartjes/vexelwall deploy/vexelwall-prod.env.example), read by the vexelwall-prod
  # doco-cd stack's compose env_file. Contents: RESEND_API_KEY, MAIL_FROM, STRIPE_WEBHOOK_SECRET, STRIPE_SECRET_KEY.
  # Create: cd secrets && agenix -e velomo-alpha/vexelwall-prod.env.age
  # Read-only deploy key on nickhartjes/vexelwall (GitHub > Settings > Deploy keys, "doco-cd@homelab-um773-01"), so
  # doco-cd can clone a repo outside the Dealdodo org that its token covers (services/doco.nix SSH_PRIVATE_KEY_FILE).
  "velomo-alpha/doco-ssh-key.age".publicKeys = [framework-13 framework-13-2] ++ velomoSystems;
  "velomo-alpha/vexelwall-prod.env.age".publicKeys = [framework-13 framework-13-2] ++ velomoSystems;

  # Pre-approved one-off Tailscale auth key tagged tag:dev; tailscaled-autoconnect logs in with it when logged out.
  "homelab-n100-02/tailscale-authkey.age".publicKeys = [framework-13 framework-13-2] ++ nanoclawSystems;

  # Hevy API key (export HEVY_API_KEY=...) for the hevy MCP server. Same
  # pattern as framework-13/hevy-api-key: decrypted to a file the hevy
  # stdio server sources. Must be bind-mounted into the agent container.
  "homelab-n100-02/hevy-api-key.age".publicKeys = [framework-13 framework-13-2] ++ nanoclawSystems;

  # Strava MCP sidecar in the Rakazo compose stack (hosts/homelab-n100-02/rakazo-mcp/README.md).
  # Decrypted to ~/rakazo/secrets/strava-mcp.env. Contents:
  #   STRAVA_CLIENT_ID=...             (your Strava API app)
  #   STRAVA_CLIENT_SECRET=...
  #   STRAVA_SEED_REFRESH_TOKEN=...    (read-only scopes; used once, to seed the token volume)
  #   SUPERGATEWAY_API_KEY=...         (openssl rand -hex 32; Rakazo sends it as the Bearer token)
  "homelab-n100-02/rakazo-strava-mcp.env.age".publicKeys = [framework-13 framework-13-2] ++ nanoclawSystems;
  # Google Health (Fitbit) MCP sidecar, same pattern. Decrypted to ~/rakazo/secrets/google-health-mcp.env:
  #   GOOGLE_HEALTH_CLIENT_ID=...          (the Google Cloud OAuth client nanoclaw used)
  #   GOOGLE_HEALTH_CLIENT_SECRET=...
  #   GOOGLE_HEALTH_SEED_REFRESH_TOKEN=... (googlehealth.*.readonly scopes; seeds the token volume once)
  #   SUPERGATEWAY_API_KEY=...             (openssl rand -hex 32; Rakazo sends it as the Bearer token)
  "homelab-n100-02/rakazo-google-health-mcp.env.age".publicKeys = [framework-13 framework-13-2] ++ nanoclawSystems;

  # numbered (Strava activity numbering, hosts/homelab-n100-02/numbered.nix, nickhartjes/numbered).
  # The container's env file. Contents (see .env.example in that repo):
  #   STRAVA_CLIENT_ID=5521            (the shared Strava API app "Numbered"; never regenerate its secret)
  #   STRAVA_CLIENT_SECRET=...
  #   STRAVA_VERIFY_TOKEN=...          (openssl rand -hex 16)
  #   PUBLIC_URL=https://numbered.hartj.es
  #   ALLOWED_ATHLETES=...             (your Strava athlete id)
  #   START_NUMBER=0
  "homelab-n100-02/numbered.env.age".publicKeys = [framework-13 framework-13-2] ++ nanoclawSystems;
  # Password of zot's ci-pusher (same value as velomo-alpha/doco-docker-config.json), for
  # pulling registry.velomo.nl/numbered/numbered. Plain password, no newline.
  "homelab-n100-02/zot-pull-password.age".publicKeys = [framework-13 framework-13-2] ++ nanoclawSystems;

  # Registration token for the cycling-hub staging deploy runner (hosts/homelab-n100-02/github-runner.nix).
  # Consumed on first registration; regenerate with
  # gh api -X POST /repos/nickhartjes/cycling-hub/actions/runners/registration-token --jq .token
  "homelab-n100-02/cycling-hub-deploy-runner-token.age".publicKeys = [framework-13 framework-13-2] ++ nanoclawSystems;

  # Cloudflare Tunnel token for the static site (hosts/homelab-n100-02/static-site.nix).
  # Contents: TUNNEL_TOKEN=<token from the Cloudflare dashboard>
  "homelab-n100-02/site-tunnel.env.age".publicKeys = [framework-13 framework-13-2] ++ nanoclawSystems;

  # age identity of the traders service; its public key is in traders-data/.age-recipients.
  # Not deployed since traders left homelab-n100-02 (2026-12-25): kept as the copy of the
  # identity that decrypts traders-data's imports/*.age and its backups.
  "homelab-n100-02/traders-age-key.age".publicKeys = [framework-13 framework-13-2] ++ nanoclawSystems;

  # SpecDeck TURN shared secret (raw value, `openssl rand -hex 32`): signalling
  # signs TURN credentials with it, coturn checks them.
  # Pre-approved one-off Tailscale auth key tagged tag:cloud; tailscaled-autoconnect logs in with it when logged out.
  "hz-cloud-01/tailscale-authkey.age".publicKeys = [framework-13 framework-13-2] ++ specdeckSystems;
  "hz-cloud-01/specdeck-turn-secret.age".publicKeys = [framework-13 framework-13-2] ++ specdeckSystems;
  # SpecDeck Cloudflare tunnel token (raw value from the dashboard's install command).
  "hz-cloud-01/specdeck-tunnel-token.age".publicKeys = [framework-13 framework-13-2] ++ specdeckSystems;
  # JA! Instituut website on hz-cloud-01 (hosts/hz-cloud-01/ja-instituut.nix).
  # ghcr-token: a GitHub token with only read:packages. staging-env: the
  # environment file from deploy/README.md (2) in the ja-instituut repo.
  "ja-instituut/ghcr-token.age".publicKeys = [framework-13 framework-13-2] ++ specdeckSystems;
  "ja-instituut/staging-env.age".publicKeys = [framework-13 framework-13-2] ++ specdeckSystems;

  # homelab-5900x-01 (build host). Reusable, pre-approved Tailscale auth key
  # tagged tag:ci; the host joins the tailnet by itself with it.
  "homelab-5900x-01/tailscale-authkey.age".publicKeys = [framework-13 framework-13-2] ++ ciSystems;
  # GitHub Actions runner registration tokens (hosts/homelab-5900x-01/ci-vm).
  # Make one with
  #   gh api -X POST /repos/Dealdodo/<repo>/actions/runners/registration-token --jq .token
  "homelab-5900x-01/velomo-rebuild-runner-token.age".publicKeys = [framework-13 framework-13-2] ++ ciSystems;
  "homelab-5900x-01/velomo-scraper-rebuild-runner-token.age".publicKeys = [framework-13 framework-13-2] ++ ciSystems;
  "homelab-5900x-01/cresendo-bladmuziek-runner-token.age".publicKeys = [framework-13 framework-13-2] ++ ciSystems;
  "homelab-5900x-01/vexelwall-runner-token.age".publicKeys = [framework-13 framework-13-2] ++ ciSystems;
  # Registration token for the cycling-hub runners (hosts/homelab-5900x-01/cycling-hub-runner.nix):
  #   gh api -X POST /repos/nickhartjes/cycling-hub/actions/runners/registration-token --jq .token
  "homelab-5900x-01/cycling-hub-runner-token.age".publicKeys = [framework-13 framework-13-2] ++ ciSystems;
  # The same repository's runner with Docker, in the CI VM.
  "homelab-5900x-01/cycling-hub-docker-runner-token.age".publicKeys = [framework-13 framework-13-2] ++ ciSystems;

  # homelab-n100-01 (Fietshub staging). Reusable, pre-approved Tailscale auth key
  # tagged tag:staging; the host joins the tailnet by itself with it.
  "homelab-n100-01/tailscale-authkey.age".publicKeys = [framework-13 framework-13-2] ++ stagingSystems;
  # homelab-n100-03 (crawler). Reusable, pre-approved Tailscale auth key tagged
  # tag:crawler; until it exists the host joins by hand (hosts/homelab-n100-03/secrets.nix).
  "homelab-n100-03/tailscale-authkey.age".publicKeys = [framework-13 framework-13-2] ++ crawlerSystems;
  # homelab-n100-04 (support). Reusable, pre-approved Tailscale auth key tagged
  # tag:infra; until it exists the host joins by hand (hosts/homelab-n100-04/secrets.nix).
  "homelab-n100-04/tailscale-authkey.age".publicKeys = [framework-13 framework-13-2] ++ infraSystems;
  # Home Assistant on homelab-n100-04 (hosts/homelab-n100-04/home-assistant.nix).
  # Each module part waits for its secret to exist.
  # Cloudflare Tunnel for ha.hartj.es (remotely managed). Contents: TUNNEL_TOKEN=<token>
  "homelab-n100-04/ha-tunnel.env.age".publicKeys = [framework-13 framework-13-2] ++ infraSystems;
  # Mosquitto passwords (plain, one line) for the MQTT users homeassistant and zigbee2mqtt.
  "homelab-n100-04/mqtt-homeassistant-password.age".publicKeys = [framework-13 framework-13-2] ++ infraSystems;
  "homelab-n100-04/mqtt-zigbee2mqtt-password.age".publicKeys = [framework-13 framework-13-2] ++ infraSystems;
  # Frigate: its Mosquitto password (plain, one line), and the RTSPS URL of the
  # G3 (camera huis) Medium stream from UniFi Protect, as rtspx://10.0.60.1:7441/<alias>
  # (rtspx: RTSPS without certificate check; the alias is the access token).
  "homelab-n100-04/mqtt-frigate-password.age".publicKeys = [framework-13 framework-13-2] ++ infraSystems;
  "homelab-n100-04/frigate-camera-huis-url.age".publicKeys = [framework-13 framework-13-2] ++ infraSystems;
  # The home-backup S3 bucket (not velomo's), as rclone env. Contents:
  # HA_BACKUP_BUCKET=<bucket>, RCLONE_CONFIG_DST_TYPE=s3, RCLONE_CONFIG_DST_PROVIDER=<…>,
  # RCLONE_CONFIG_DST_ENDPOINT=<…>, RCLONE_CONFIG_DST_REGION=<…>,
  # RCLONE_CONFIG_DST_ACCESS_KEY_ID=<…>, RCLONE_CONFIG_DST_SECRET_ACCESS_KEY=<…>
  "homelab-n100-04/ha-backup-s3.env.age".publicKeys = [framework-13 framework-13-2] ++ infraSystems;
  # HA backup encryption key, for restores only; not deployed to any host.
  "homelab-n100-04/ha-backup-encryption-key.age".publicKeys = [framework-13 framework-13-2];
  # healthchecks.io ping URL of the home-assistant-backup check (period 1 day, grace 2 h).
  "homelab-n100-04/ha-backup-healthcheck-url.age".publicKeys = [framework-13 framework-13-2] ++ infraSystems;
  # Wi-Fi fallback (SSID IoT, WPA2) for wpa_supplicant's secretsFile. Contents:
  # iot_psk=<passphrase>
  "homelab-n100-01/wifi.env.age".publicKeys = [framework-13 framework-13-2] ++ stagingSystems;
  # Cloudflare Tunnel token (dashboard, Zero Trust, Networks, Tunnels) for
  # staging (rondigo, grafana-rondigo and mailpit-rondigo on hartj.es). Used only
  # by this host; never share a tunnel between machines.
  "homelab-n100-01/cloudflare-tunnel-token.age".publicKeys = [framework-13 framework-13-2] ++ stagingSystems;
  # Private key of a read-only deploy key of nickhartjes/cycling-hub (GitHub id 173858467):
  # the staging module fetches the repository with it (githubDeployKeyFile).
  "homelab-n100-01/github-deploy-key.age".publicKeys = [framework-13 framework-13-2] ++ stagingSystems;
  # Caddy basic auth for the staging sites: STAGING_AUTH_USER=<user> and
  # STAGING_AUTH_HASH=<caddy hash-password output> (caddyEnvironmentFile).
  # Private half of the deploy workflow's SSH key (public half in deployAuthorizedKeys,
  # hosts/homelab-n100-01/staging.nix). Not for the host: it is the GitHub secret
  # STAGING_SSH_KEY, kept here so it can be set again.
  #   agenix -d homelab-n100-01/ci-staging-ssh-key.age | gh secret set STAGING_SSH_KEY -R nickhartjes/cycling-hub
  "homelab-n100-01/ci-staging-ssh-key.age".publicKeys = [framework-13 framework-13-2];

  # Bladmuziek (github.com/nickhartjes/cresendo-bladmuziek, deploy/README.md).
  # Server on homelab-n100-02 (hosts/homelab-n100-02/bladmuziek.nix):
  #   api.env:     SMTP_URL, S3_ACCESS_KEY_ID (GK + 24 hex), S3_SECRET_ACCESS_KEY (64 hex)
  #   garage.env:  GARAGE_RPC_SECRET (64 hex), GARAGE_ADMIN_TOKEN
  #   db-password: raw password of the `bladmuziek` database role, for the worker
  # OMR worker on wsl-t3 (hosts/wsl-t3/bladmuziek-worker.nix):
  #   worker.env:  DATABASE_PASSWORD, S3_ACCESS_KEY_ID, S3_SECRET_ACCESS_KEY (same values as above)
  "bladmuziek/api.env.age".publicKeys = [framework-13 framework-13-2] ++ nanoclawSystems;
  "bladmuziek/garage.env.age".publicKeys = [framework-13 framework-13-2] ++ nanoclawSystems;
  "bladmuziek/db-password.age".publicKeys = [framework-13 framework-13-2] ++ nanoclawSystems;
  # tunnel.env: TUNNEL_TOKEN for the bladmuziek-n100 tunnel (hartj.es Cloudflare account)
  "bladmuziek/tunnel.env.age".publicKeys = [framework-13 framework-13-2] ++ nanoclawSystems;
  "bladmuziek/worker.env.age".publicKeys = [framework-13 framework-13-2 wsl-t3 homelab-5900x-01];
  # Android release signing key (PKCS12, alias bladmuziek) and its password, used by
  # `just android-release` on a laptop. Losing it means players cannot install updates.
  "bladmuziek/android-release.jks.age".publicKeys = [framework-13 framework-13-2];
  "bladmuziek/android-release-password.age".publicKeys = [framework-13 framework-13-2];
}
