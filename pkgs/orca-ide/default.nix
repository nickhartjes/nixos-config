# Orca — agent development environment (https://www.onorca.dev), packaged from
# the upstream Electron AppImage. Upstream releases almost daily; bump version
# and hash with `nix store prefetch-file <AppImage url>`.
{
  appimageTools,
  fetchurl,
}: let
  pname = "orca";
  version = "1.4.307";

  src = fetchurl {
    url = "https://github.com/stablyai/orca/releases/download/v${version}/orca-linux.AppImage";
    hash = "sha256-qCuI7kCoq2cDQy4Pt3GD6QS9WAZc7chJsE4LX99X10Y=";
  };

  contents = appimageTools.extract {inherit pname version src;};
in
  appimageTools.wrapType2 {
    inherit pname version src;

    extraInstallCommands = ''
      install -Dm444 ${contents}/orca-ide.desktop $out/share/applications/orca.desktop
      # Upstream dropped its text/markdown and CSV claims in 1.4.307, so the
      # MimeType rewrite is gone; only Exec still needs fixing.
      substituteInPlace $out/share/applications/orca.desktop \
        --replace-fail 'Exec=AppRun' 'Exec=orca'
      cp -r ${contents}/usr/share/icons $out/share/
    '';

    meta = {
      description = "Agent development environment for running coding agents in parallel worktrees";
      homepage = "https://www.onorca.dev";
      mainProgram = "orca";
      platforms = ["x86_64-linux"];
    };
  }
