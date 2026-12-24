# Secrets for homelab-5900x-01. The host decrypts them with its SSH host key,
# seeded by `just install-homelab-5900x-01` from
# ~/.local/state/homelab-5900x-01-extra.
{lib, ...}: let
  tailscaleKey = ../../secrets/homelab-5900x-01/tailscale-authkey.age;
in {
  # A reusable, pre-approved Tailscale auth key tagged tag:ci (Tailscale admin
  # console, Settings, Keys). Create it with
  # `cd secrets && agenix -e homelab-5900x-01/tailscale-authkey.age`.
  # Until it exists, the host joins the tailnet by hand (`sudo tailscale up`)
  # and keeps SSH open on the LAN (configuration.nix).
  age.secrets =
    lib.optionalAttrs (builtins.pathExists tailscaleKey) {
      "homelab-5900x-01/tailscale-authkey" = {
        file = tailscaleKey;
        owner = "root";
        mode = "400";
      };
    }
    # The video jobs that ran on wsl-t3 (the same PC): same secrets and paths as
    # there and on the Framework (users/nh/secrets.nix).
    // {
      # OAuth desktop-client JSON for the video upload CLI (/run/agenix/video-upload-client).
      video-upload-client = {
        file = ../../secrets/nh/video-upload-client.age;
        owner = "nh";
        group = "users";
        mode = "400";
      };
      # API key for the hosted text-to-speech service.
      tts-key = {
        file = ../../secrets/nh/tts-key.age;
        path = "/home/nh/.config/tts/key";
        owner = "nh";
        group = "users";
        mode = "400";
      };
    }
    # Instagram API token for posting the channel's Reels, once it exists
    # (agenix -e nh/instagram-token.age on the Framework).
    // lib.optionalAttrs (builtins.pathExists ../../secrets/nh/instagram-token.age) {
      instagram-token = {
        file = ../../secrets/nh/instagram-token.age;
        path = "/home/nh/.config/instagram/token";
        owner = "nh";
        group = "users";
        mode = "400";
      };
    };
}
