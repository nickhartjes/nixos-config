# SolidCraft — open-source parametric 3D CAD in Rust (https://solidcraft.io),
# packaged from the upstream AppImage. Bump version and hash with
# `nix store prefetch-file <AppImage url>`.
{
  appimageTools,
  buildFHSEnv,
  fetchurl,
}: let
  pname = "solidcraft";
  version = "0.57.0";

  src = fetchurl {
    url = "https://github.com/tangency-labs/solidcraft/releases/download/v${version}/solidcraft-${version}-linux-x86_64.AppImage";
    hash = "sha256-UhmLsdnc1asTSUlRumlVLqxFKThVL66nSMYZ3TsEqFs=";
  };

  contents = appimageTools.extract {inherit pname version src;};

  # The AppImage also ships a headless CLI, but AppRun always execs the GUI.
  # Run it in the same FHS environment wrapType2 uses for the GUI.
  cli = buildFHSEnv (appimageTools.defaultFhsEnvArgs
    // {
      pname = "solidcraft-cli";
      inherit version;
      runScript = "${contents}/usr/bin/solidcraft-cli";
    });
in
  appimageTools.wrapType2 {
    inherit pname version src;

    # The desktop file already execs `solidcraft`, the wrapper's binary name.
    extraInstallCommands = ''
      install -Dm444 ${contents}/io.tangencylabs.solidcraft.desktop -t $out/share/applications
      cp -r ${contents}/usr/share/icons $out/share/
      ln -s ${cli}/bin/solidcraft-cli $out/bin/solidcraft-cli
    '';

    meta = {
      description = "Open-source parametric 3D CAD application";
      homepage = "https://solidcraft.io";
      mainProgram = "solidcraft";
      platforms = ["x86_64-linux"];
    };
  }
