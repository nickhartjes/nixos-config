
# List available commands
default:
    @just --list

# Deploy system configuration. Remote sudo authenticates via the forwarded SSH
# agent (security.pam.sshAgentAuth), so no password prompt. The forwarded agent
# is a temporary one holding the key with confirm-on-use (ssh-add -c), so a
# compromised server can't sign silently; the everyday agent never leaves
# this machine.
deploy SYSTEM *ARGS:
    #!/usr/bin/env bash
    set -euo pipefail
    eval "$(SSH_ASKPASS="$(command -v ssh-askpass-session)" SSH_ASKPASS_REQUIRE=force ssh-agent -s)" >/dev/null
    trap 'ssh-agent -k >/dev/null' EXIT
    ssh-add -q -c ~/.ssh/id_ed25519
    NIX_SSHOPTS="-o ForwardAgent=yes -o AddKeysToAgent=no" nixos-rebuild switch --flake .#{{SYSTEM}} --target-host {{SYSTEM}} --elevate=sudo {{ARGS}}

# Deploy with a sudo password prompt, for hosts without sshAgentAuth yet
deploy-password SYSTEM:
    just deploy {{SYSTEM}} --ask-sudo-password

# Deploy velomo-alpha (production host: doco-cd, zot registry, beszel, scraper-app stack)
deploy-velomo:
    just deploy velomo-alpha

# Build on the Framework and activate on WSL over its Tailscale connection.
# TARGET can be the MagicDNS name or the WSL node's Tailscale IP.
deploy-wsl TARGET="wsl-t3":
    just deploy wsl-t3 --target-host nh@{{TARGET}}

# Update flake
update:
    nix flake update

# Check flake
check:
    nix flake check --no-build
    nix fmt -- --check .

# Show flake info
show:
    nix flake show

# Build system configuration
build SYSTEM:
    nixos-rebuild build --flake .#{{SYSTEM}}

# Enter a development shell
dev-shell:
    nix develop


# Tools come from the pinned nixpkgs (nix.registry follows flake.lock) or
# from this flake's own inputs, never from a remote HEAD.
deadcode:
    nix run nixpkgs#deadnix

formatter:
    nix fmt -- .


install-flake:
    export NIX_CONFIG="experimental-features = nix-command flakes"
    nix-shell -p git --run "git clone https://github.com/nickhartjes/nixos-config.git"


# Build the custom NixOS ISO for installation
build-iso:
    nix build ./installation/iso-minimal#nixosConfigurations.installationIso.config.system.build.isoImage --out-link installation/iso-result


clean-install HOSTNAME:
    export NIX_CONFIG="experimental-features = nix-command flakes"
    nix-shell -p git --run "git clone https://github.com/nickhartjes/nixos-config.git ~/nixos-config"
    sudo nix --experimental-features "nix-command flakes" run --inputs-from ~/nixos-config disko -- --mode destroy,format,mount ~/nixos-config/hosts/{{HOSTNAME}}/disko-config.nix
    cd ~/nixos-config && sudo nixos-install --flake .#{{HOSTNAME}}


# Install a host remotely with nixos-anywhere. EXTRA is a directory mirroring
# the target's filesystem root; seeding /etc/ssh/ssh_host_ed25519_key there lets
# agenix decrypt on the very first boot, avoiding an install-then-rekey pass.
# Usage: just install-nanoclaw 10.0.60.51
install-nanoclaw IP EXTRA="/home/nh/.local/state/n100-nanoclaw-extra":
    nix run nixpkgs#nixos-anywhere -- \
        --extra-files {{EXTRA}} \
        --flake .#n100-nanoclaw \
        root@{{IP}}

# NixOS desktop VM in UTM on the MacBook (aarch64). This machine can't build
# aarch64, so the VM's installer builds its own system (--build-on remote);
# evaluation stays here, which is what fetches the private flake inputs.
# Steps: docs/macbook-utm.md. Usage: just install-macbook-utm 192.168.1.50
install-macbook-utm IP EXTRA="/home/nh/.local/state/macbook-utm-extra":
    nix run nixpkgs#nixos-anywhere -- \
        --build-on remote \
        --extra-files {{EXTRA}} \
        --flake .#macbook-utm \
        root@{{IP}}

# Same for the Hetzner Cloud TURN relay. Usage: just install-hetzner-specdeck 2.31.128.103
install-hetzner-specdeck IP EXTRA="/home/nh/.local/state/hetzner-specdeck-extra":
    nix run nixpkgs#nixos-anywhere -- \
        --extra-files {{EXTRA}} \
        --flake .#hetzner-specdeck \
        root@{{IP}}
