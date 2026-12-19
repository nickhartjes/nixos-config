# Rakazo desktop app (https://github.com/elie222/rakazo), packaged from the
# upstream Electron AppImage. Used as a client for the self-hosted server on
# homelab-n100-02 (Existing instance -> https://homelab-n100-02.barking-morpho.ts.net:9443).
# Keep the version equal to the server's RAKAZO_IMAGE_TAG (~/rakazo/.env there):
# the in-app updater cannot replace a store path, so this pin is the version.
# Bump: `nix store prefetch-file <AppImage url>` for the new hash.
{
  appimageTools,
  fetchurl,
}: let
  pname = "rakazo";
  version = "0.28.1";

  src = fetchurl {
    url = "https://github.com/elie222/rakazo/releases/download/v${version}/Rakazo-${version}.AppImage";
    hash = "sha256-RdCau2Sp7dWNGORrHdPl8yX89GXJY4dLqT5zO4vmwVY=";
  };

  contents = appimageTools.extract {inherit pname version src;};
in
  appimageTools.wrapType2 {
    inherit pname version src;

    extraInstallCommands = ''
      install -Dm444 ${contents}/rakazo.desktop $out/share/applications/rakazo.desktop
      # Upstream launches with --no-sandbox; NixOS allows unprivileged user
      # namespaces, so Chromium's own sandbox works and stays on.
      substituteInPlace $out/share/applications/rakazo.desktop \
        --replace-fail 'Exec=AppRun --no-sandbox %U' 'Exec=rakazo %U'
      cp -r ${contents}/usr/share/icons $out/share/
    '';

    meta = {
      description = "Open source persistent AI bots (desktop client)";
      homepage = "https://github.com/elie222/rakazo";
      mainProgram = "rakazo";
      platforms = ["x86_64-linux"];
    };
  }
