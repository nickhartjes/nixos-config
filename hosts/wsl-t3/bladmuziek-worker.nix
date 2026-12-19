{config, ...}: {
  # Bladmuziek OMR worker (github.com/nickhartjes/cresendo-bladmuziek, deploy/README.md):
  # homr on the RX 7900 XTX through WSL's /dev/dxg, as in development. It reaches the
  # server on homelab-n100-02 over Tailscale. While Windows sleeps, jobs wait in the queue.
  age.secrets."bladmuziek/worker.env" = {
    file = ../../secrets/bladmuziek/worker.env.age;
    owner = "root";
    mode = "400";
  };

  services.bladmuziek.worker = {
    enable = true;
    serverHost = "homelab-n100-02";
    serverDatabasePort = 5433;
    gpu = "rocm-wsl";
    # archive.ubuntu.com was unreachable on 2026-12-01; the NL mirror also serves security updates.
    ubuntuMirror = "http://nl.archive.ubuntu.com/ubuntu/";
    environmentFile = config.age.secrets."bladmuziek/worker.env".path;
  };
}
