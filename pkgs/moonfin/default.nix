# Moonfin — Jellyfin/Emby client (https://github.com/Moonfin-Client/Moonfin-Core),
# packaged from the upstream Flutter AppImage, which bundles its own mpv/ffmpeg
# stack. Upstream tags have no "v" prefix. Bump version and both hashes with
# `nix store prefetch-file <AppImage url>`.
{
  lib,
  stdenv,
  appimageTools,
  fetchurl,
}: let
  pname = "moonfin";
  version = "3.2.0";

  sources = {
    x86_64-linux = {
      arch = "Linux";
      hash = "sha256-1JbG/Xu4RjJTN90dOdg3c2hpZDQXedXtfNghnQj+fMk=";
    };
    aarch64-linux = {
      arch = "LinuxARM64";
      hash = "sha256-eZ/lAHQG8POnck2SELod06LZGXPq4yAG+KaipM2/nP4=";
    };
  };
  source = sources.${stdenv.hostPlatform.system} or (throw "moonfin: unsupported system ${stdenv.hostPlatform.system}");

  src = fetchurl {
    url = "https://github.com/Moonfin-Client/Moonfin-Core/releases/download/${version}/Moonfin_${source.arch}_v${version}.AppImage";
    inherit (source) hash;
  };

  contents = appimageTools.extract {inherit pname version src;};
in
  appimageTools.wrapType2 {
    inherit pname version src;

    # Hardware video decode and GL for the bundled mpv backend.
    extraPkgs = pkgs:
      with pkgs; [
        libva
        libvdpau
        libxv
        libepoxy
        libpulseaudio
        pipewire
      ];

    extraInstallCommands = ''
      install -Dm444 ${contents}/org.moonfin.linux.desktop $out/share/applications/org.moonfin.linux.desktop
      install -Dm444 ${contents}/org.moonfin.linux.png $out/share/icons/hicolor/512x512/apps/org.moonfin.linux.png
    '';

    meta = {
      description = "Jellyfin and Emby media client";
      homepage = "https://github.com/Moonfin-Client/Moonfin-Core";
      license = lib.licenses.gpl3Only;
      mainProgram = "moonfin";
      platforms = builtins.attrNames sources;
      sourceProvenance = [lib.sourceTypes.binaryNativeCode];
    };
  }
