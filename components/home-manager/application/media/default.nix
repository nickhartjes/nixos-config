{pkgs, ...}: {
  imports = [
    ./freetube.nix
    ./grayjay.nix
    ./kdenlive.nix
    ./moonfin.nix
    ./mpv.nix
    ./obs.nix
    ./vlc.nix
    ./voicestudio.nix
  ];
}
