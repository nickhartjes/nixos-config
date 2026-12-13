# VoiceStudio — local voice cloning, TTS, dubbing and transcription
# (https://voicestudio.sh), packaged from the upstream Electron AppImage.
# On first run the app uses its bundled uv to build a Python backend and pull
# model weights (~10 GB) into the user's data dir; the FHS env gives those
# wheels the /usr/lib they expect. Bump version and hash with
# `nix store prefetch-file <AppImage url>`.
{
  appimageTools,
  fetchurl,
}: let
  pname = "voicestudio";
  version = "0.5.10";

  src = fetchurl {
    url = "https://github.com/VoiceStudio-Labs/VoiceStudio/releases/download/v${version}/VoiceStudio-${version}-linux-x64.AppImage";
    hash = "sha256-8zyRGy/3W/71vTKXAs2KMGWTr7QTnaJYDjrfqnWHwmU=";
  };

  contents = appimageTools.extract {inherit pname version src;};
in
  appimageTools.wrapType2 {
    inherit pname version src;

    # Audio I/O and the libs torch/ffmpeg wheels dlopen from the uv venv.
    extraPkgs = pkgs:
      with pkgs; [
        ffmpeg
        libsndfile
        portaudio
        alsa-lib
        libpulseaudio
        pipewire
        vulkan-loader
        stdenv.cc.cc.lib
        zlib
      ];

    profile = ''
      export SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt
    '';

    extraInstallCommands = ''
      install -Dm444 ${contents}/VoiceStudio.desktop $out/share/applications/voicestudio.desktop
      substituteInPlace $out/share/applications/voicestudio.desktop \
        --replace-fail 'Exec=AppRun %U' 'Exec=voicestudio %U'
      cp -r ${contents}/usr/share/icons $out/share/
    '';

    meta = {
      description = "Local voice cloning, TTS, dubbing and transcription";
      homepage = "https://voicestudio.sh";
      mainProgram = "voicestudio";
      platforms = ["x86_64-linux"];
    };
  }
