{config, ...}: {
  age.secrets = {
    # Tailscale auth key (tag:dev), for tailscaled-autoconnect (configuration.nix).
    "homelab-n100-02/tailscale-authkey" = {
      file = ../../secrets/homelab-n100-02/tailscale-authkey.age;
      owner = "root";
      mode = "400";
    };
    # Telegram bot token, read by systemd.services.nanoclaw (Phase B) via
    # EnvironmentFile. Stays under /run/agenix; root-only is fine because
    # systemd reads EnvironmentFile as root before dropping to nh.
    "homelab-n100-02/telegram-bot-token.env" = {
      file = ../../secrets/homelab-n100-02/telegram-bot-token.env.age;
      owner = "root";
      mode = "400";
    };
    # Hevy API key. Decrypted to the path the hevy MCP server sources.
    # owner=nh so the user's process can read it.
    "homelab-n100-02/hevy-api-key" = {
      file = ../../secrets/homelab-n100-02/hevy-api-key.age;
      path = "/home/nh/.config/hevy-mcp.env";
      owner = "nh";
      mode = "400";
    };
    # Deploy key for pushing the Obsidian vault.
    "homelab-n100-02/obsidian-deploy-key" = {
      file = ../../secrets/homelab-n100-02/obsidian-deploy-key.age;
      path = "/home/nh/.ssh/id_obsidian";
      owner = "nh";
      mode = "400";
    };
    # Deploy key for cloning/pushing the private nickhartjes/nanoclaw
    # mirror of upstream nanoclaw (forks can't be private, so it's
    # mirrored into a separate private repo).
    # Claude OAuth token, consumed by the agent container via mount-by-reference
    # (nanoclaw refuses credential VALUES in container env; absolute paths are
    # the sanctioned channel). owner=nh so the host process can mount it.
    "homelab-n100-02/anthropic-token" = {
      file = ../../secrets/homelab-n100-02/anthropic-token.age;
      path = "/home/nh/.config/nanoclaw-anthropic-token";
      owner = "nh";
      mode = "400";
    };
    "homelab-n100-02/nanoclaw-deploy-key" = {
      file = ../../secrets/homelab-n100-02/nanoclaw-deploy-key.age;
      path = "/home/nh/.ssh/id_nanoclaw";
      owner = "nh";
      mode = "400";
    };
    # Deploy key for cloning/pushing the private nickhartjes/training repo
    # (the Training Obsidian vault, split out so the agent cannot reach the
    # main vault).
    "homelab-n100-02/training-deploy-key" = {
      file = ../../secrets/homelab-n100-02/training-deploy-key.age;
      path = "/home/nh/.ssh/id_training";
      owner = "nh";
      mode = "400";
    };
    # traders daily digest: Telegram token + chat id, read as root via EnvironmentFile.
    "homelab-n100-02/traders-telegram.env" = {
      file = ../../secrets/homelab-n100-02/traders-telegram.env.age;
      owner = "root";
      mode = "400";
    };
    # Read-only deploy key for pulling nickhartjes/traders-data.
    "homelab-n100-02/traders-data-deploy-key" = {
      file = ../../secrets/homelab-n100-02/traders-data-deploy-key.age;
      path = "/home/nh/.ssh/id_traders_data";
      owner = "nh";
      mode = "400";
    };
    # Write deploy key for pushing traders backups (backups branch only).
    "homelab-n100-02/traders-backup-key" = {
      file = ../../secrets/homelab-n100-02/traders-backup-key.age;
      path = "/home/nh/.ssh/id_traders_backup";
      owner = "nh";
      mode = "400";
    };
    # age identity for decrypting traders-data imports as nh.
    "homelab-n100-02/traders-age-key" = {
      file = ../../secrets/homelab-n100-02/traders-age-key.age;
      path = "/home/nh/.config/traders/age.key";
      owner = "nh";
      mode = "400";
    };
  };
}
