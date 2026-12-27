# Hartzner, the homelab that serves nickhartjes.nl, and the live status the site
# shows (design: "Live status contract"). Shared by the exporter on
# homelab-n100-04 and the fetcher on homelab-n100-02, so both enforce the same
# allowlist.
{
  # Exactly these hosts, in the order the site lists them. Never hz-cloud-01,
  # homelab-5900x-01, wsl-t3 or laptops.
  hosts = [
    "homelab-n100-02"
    "homelab-um773-01"
    "homelab-n100-03"
    "homelab-n100-04"
    "homelab-n100-01"
  ];

  # homelab-n100-04 serves the filtered status.json here, on tailscale0 only.
  port = 9788;
  # Tailscale IPs (`tailscale ip -4` on each host, 2026-12-27).
  exporterAddress = "100.87.171.44"; # homelab-n100-04
  fetcherAddress = "100.101.27.10"; # homelab-n100-02
}
