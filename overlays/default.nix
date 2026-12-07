{inputs, ...}: {
  # This one brings our custom packages from the 'pkgs' directory
  additions = final: _prev: import ../pkgs {pkgs = final;};

  # This one contains whatever you want to overlay
  # You can change versions, add patches, set compilation flags, anything really.
  # https://nixos.wiki/wiki/Overlays
  modifications = final: prev:
    (import ./python-workarounds.nix final prev)
    // (import ./antigravity-cli.nix final prev)
    // {
      # gVisor 20261116 runs its sandbox kernel as separate "sidecar" binaries that runsc
      # looks for in bin/gvisor-bin/, next to itself. The nixpkgs package builds only runsc
      # and the shim, so every container fails with `sidecar "gvisor_sentry" not usable`.
      # Build the Go and C sidecars too and install them under their expected names. Drop this once
      # nixpkgs builds them itself.
      gvisor = prev.gvisor.overrideAttrs (old: {
        subPackages =
          old.subPackages
          ++ [
            "runsc/cmd/sentry"
            "runsc/cmd/netgofer"
            "runsc/cmd/metricserver"
            "runsc/checkpointgofer"
          ];
        postInstall =
          ''
            mkdir -p $out/bin/gvisor-bin
            mv $out/bin/sentry $out/bin/gvisor-bin/gvisor_sentry
            mv $out/bin/netgofer $out/bin/gvisor-bin/runsc-netgofer
            mv $out/bin/metricserver $out/bin/gvisor-bin/runsc-metric-server
            mv $out/bin/checkpointgofer $out/bin/gvisor-bin/checkpointgofer
            # The three C sidecars are freestanding (their own _start, no libc).
            for c in prewarmer:gvisor-sentry-prewarmer fdparking:runsc-fd-parking procumounter:gvisor-proc-umounter; do
              $CC -O2 -static -nostdlib -ffreestanding -fno-stack-protector -fno-builtin -fno-pie -no-pie \
                -o $out/bin/gvisor-bin/''${c#*:} runsc/''${c%%:*}/''${c%%:*}.c
            done
          ''
          + old.postInstall;
      });

      bambu-studio = prev.appimageTools.wrapType2 rec {
        name = "BambuStudio";
        pname = "bambu-studio";
        version = "02.04.00.70";
        ubuntu_version = "24.04_PR-8834";

        src = prev.fetchurl {
          url = "https://github.com/bambulab/BambuStudio/releases/download/v${version}/Bambu_Studio_ubuntu-${ubuntu_version}.AppImage";
          sha256 = "sha256:26bc07dccb04df2e462b1e03a3766509201c46e27312a15844f6f5d7fdf1debd";
        };

        profile = ''
          export SSL_CERT_FILE="${prev.cacert}/etc/ssl/certs/ca-bundle.crt"
          export GIO_MODULE_DIR="${prev.glib-networking}/lib/gio/modules/"
        '';

        extraPkgs = pkgs:
          with pkgs; [
            cacert
            glib
            glib-networking
            gst_all_1.gst-plugins-bad
            gst_all_1.gst-plugins-base
            gst_all_1.gst-plugins-good
            webkitgtk_4_1
          ];
      };
    };

  unstable-packages = final: _prev: {
    unstable = import inputs.nixpkgs-unstable {
      system = final.stdenv.hostPlatform.system;
      config.allowUnfree = true;
      overlays = [(import ./antigravity-cli.nix)];
    };
  };
}
