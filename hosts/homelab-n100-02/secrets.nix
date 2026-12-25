{config, ...}: {
  age.secrets = {
    # Tailscale auth key (tag:dev), for tailscaled-autoconnect (configuration.nix).
    "homelab-n100-02/tailscale-authkey" = {
      file = ../../secrets/homelab-n100-02/tailscale-authkey.age;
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
  };
}
