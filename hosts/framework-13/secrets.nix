{lib, ...}: {
  age = {
    # Must be readable at activation time, which runs BEFORE /home is mounted
    # (only /persist and /var/log are neededForBoot -- see disko-config.nix).
    # Anything under /home/nh/.ssh is absent at that point, so agenix found no
    # identities and every secret silently failed to decrypt. The host key is
    # on /, so it is always there.
    #
    # mkForce because users/nh/secrets.nix contributes two /home/nh/.ssh paths
    # to this list. agenix skips them (test -r || continue) but warns about each
    # on every activation. The other hosts importing that module still need
    # them -- their host keys are not recipients -- so override here, not there.
    identityPaths = lib.mkForce ["/etc/ssh/ssh_host_ed25519_key"];
    secrets = {
      # Grafana MCP service-account token (GRAFANA_SA_TOKEN). The grafana MCP
      # in scraper's .mcp.json sources it in its own command; see users/nh.nix.
      "framework-13/grafana-sa-token" = {
        file = ../../secrets/framework-13/grafana-sa-token.age;
        path = "/home/nh/.config/velomo-grafana-sa.env";
        owner = "nh";
        mode = "400";
      };
      # Hevy API key for the hevy MCP in the NH Obsidian vault's .mcp.json.
      # The hevy MCP command sources it; it is not exported to the shell.
      "framework-13/hevy-api-key" = {
        file = ../../secrets/framework-13/hevy-api-key.age;
        path = "/home/nh/.config/hevy-mcp.env";
        owner = "nh";
        mode = "400";
      };
      # Home Assistant token (user "claude", not an admin) for Claude Code's
      # home-assistant MCP server. Its headersHelper reads it at connect time
      # (components/home-manager/application/ai/claude-code.nix).
      "framework-13/ha-mcp-token" = {
        file = ../../secrets/framework-13/ha-mcp-token.age;
        path = "/home/nh/.config/ha-mcp-token";
        owner = "nh";
        mode = "400";
      };
      # Home Assistant admin token, for admin work over HA's REST/websocket
      # API. Not used by the MCP server, which stays on the non-admin token.
      "framework-13/ha-admin-token" = {
        file = ../../secrets/framework-13/ha-admin-token.age;
        path = "/home/nh/.config/ha-admin-token";
        owner = "nh";
        mode = "400";
      };
    };
  };
}
