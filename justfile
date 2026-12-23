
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
    if [ "{{SYSTEM}}" = "$(hostname)" ] && [[ " {{ARGS}} " != *" --target-host "* ]]; then
        exec nixos-rebuild switch --flake .#{{SYSTEM}} --elevate=sudo {{ARGS}}
    fi
    eval "$(SSH_ASKPASS="$(command -v ssh-askpass-session)" SSH_ASKPASS_REQUIRE=force ssh-agent -s)" >/dev/null
    trap 'ssh-agent -k >/dev/null' EXIT
    ssh-add -q -c ~/.ssh/id_ed25519
    NIX_SSHOPTS="-o ForwardAgent=yes -o AddKeysToAgent=no" nixos-rebuild switch --flake .#{{SYSTEM}} --target-host {{SYSTEM}} --elevate=sudo {{ARGS}}

# Deploy every host defined in hosts/registry.nix.
# Remote servers deploy first, then other remote hosts, then the local machine
# so a local switch never interrupts in-flight SSH deploys. Unreachable hosts
# (e.g. wsl-t3 when Windows is off, or macbook-utm when stopped) are skipped
# and reported in the summary.
deploy-all *ARGS:
    #!/usr/bin/env bash
    set -euo pipefail

    local_host="$(hostname)"
    local_system="$(uname -m)-linux"
    orig_ssh_auth_sock="${SSH_AUTH_SOCK:-}"

    # Read host, kind, and system from hosts/registry.nix without forcing
    # NixOS module evaluation.
    mapfile -t entries < <(
        nix eval --impure --raw --expr '
            let
                r = import ./hosts/registry.nix { inputs = {}; };
                names = builtins.attrNames r;
            in
                builtins.concatStringsSep "\n" (
                    builtins.map (n: "${n}\t${r.${n}.kind}\t${r.${n}.system}") names
                )
        '
    )

    servers=()
    remotes=()
    locals=()
    for entry in "${entries[@]}"; do
        IFS=$'\t' read -r host kind system <<< "$entry"
        if [ "$host" = "$local_host" ]; then
            locals+=("$host"$'\t'"$system")
        elif [ "$kind" = "server" ]; then
            servers+=("$host"$'\t'"$system")
        else
            remotes+=("$host"$'\t'"$system")
        fi
    done

    # Probe remote reachability silently with the everyday agent before
    # starting the confirm-on-use deploy agent.
    can_probe=0
    if [ -n "$orig_ssh_auth_sock" ] && SSH_AUTH_SOCK="$orig_ssh_auth_sock" ssh-add -l >/dev/null 2>&1; then
        can_probe=1
    fi

    remote_targets=()
    unreachable=()
    for entry in "${servers[@]}" "${remotes[@]}"; do
        IFS=$'\t' read -r host system <<< "$entry"
        if [ "$can_probe" -eq 1 ] && ! SSH_AUTH_SOCK="$orig_ssh_auth_sock" ssh -o ConnectTimeout=5 -o BatchMode=yes -o ForwardAgent=no "nh@${host}" true >/dev/null 2>&1; then
            echo "==> Skipping ${host} (unreachable)"
            unreachable+=("$host")
            continue
        fi
        remote_targets+=("$entry")
    done

    succeeded=()
    failed=()

    if [ "${#remote_targets[@]}" -gt 0 ]; then
        eval "$(SSH_ASKPASS="$(command -v ssh-askpass-session)" SSH_ASKPASS_REQUIRE=force ssh-agent -s)" >/dev/null
        trap 'ssh-agent -k >/dev/null' EXIT
        ssh-add -q -c ~/.ssh/id_ed25519

        for entry in "${remote_targets[@]}"; do
            IFS=$'\t' read -r host system <<< "$entry"
            echo "==> Deploying ${host} (${system})"
            cmd=(
                nixos-rebuild switch
                --flake ".#${host}"
                --target-host "nh@${host}"
                --elevate=sudo
            )
            if [ "$system" != "$local_system" ]; then
                cmd+=(--build-host "nh@${host}")
            fi
            # macbook-utm does not enable security.pam.sshAgentAuth yet.
            if [ "$host" = "macbook-utm" ]; then
                cmd+=(--ask-sudo-password)
            fi
            if NIX_SSHOPTS="-o ForwardAgent=yes -o AddKeysToAgent=no -o ConnectTimeout=10" "${cmd[@]}" {{ARGS}}; then
                succeeded+=("$host")
            else
                echo "==> Failed: ${host}" >&2
                failed+=("$host")
            fi
        done
    fi

    for entry in "${locals[@]}"; do
        IFS=$'\t' read -r host system <<< "$entry"
        echo "==> Deploying ${host} locally (${system})"
        if nixos-rebuild switch --flake ".#${host}" --elevate=sudo {{ARGS}}; then
            succeeded+=("$host")
        else
            echo "==> Failed: ${host}" >&2
            failed+=("$host")
        fi
    done

    echo ""
    echo "=== Deploy summary ==="
    echo "Succeeded (${#succeeded[@]}): ${succeeded[*]:-none}"
    echo "Unreachable (${#unreachable[@]}): ${unreachable[*]:-none}"
    echo "Failed (${#failed[@]}): ${failed[*]:-none}"

    if [ "${#failed[@]}" -gt 0 ]; then
        exit 1
    fi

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
# Usage: just install-homelab-n100-02 10.0.60.51
install-homelab-n100-02 IP EXTRA="/home/nh/.local/state/homelab-n100-02-extra":
    nix run nixpkgs#nixos-anywhere -- \
        --extra-files {{EXTRA}} \
        --flake .#homelab-n100-02 \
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

# Same for the Fietshub staging N100 at home. Boot the NixOS live ISO, make
# root reachable over SSH (docs in hosts/homelab-n100-01/default.nix), then:
# just install-homelab-n100-01 10.0.x.y
install-homelab-n100-01 IP EXTRA="/home/nh/.local/state/homelab-n100-01-extra":
    nix run nixpkgs#nixos-anywhere -- \
        --extra-files {{EXTRA}} \
        --flake .#homelab-n100-01 \
        root@{{IP}}

# Same for homelab-n100-03 (CHUWI LarkBox X): boot the NixOS live ISO, put your
# keys on root, then: just install-homelab-n100-03 10.0.x.y
install-homelab-n100-03 IP EXTRA="/home/nh/.local/state/homelab-n100-03-extra":
    nix run nixpkgs#nixos-anywhere -- \
        --extra-files {{EXTRA}} \
        --flake .#homelab-n100-03 \
        root@{{IP}}

# Same for homelab-n100-04 (CHUWI LarkBox X): just install-homelab-n100-04 10.0.x.y
install-homelab-n100-04 IP EXTRA="/home/nh/.local/state/homelab-n100-04-extra":
    nix run nixpkgs#nixos-anywhere -- \
        --extra-files {{EXTRA}} \
        --flake .#homelab-n100-04 \
        root@{{IP}}

# Same for the 5900X build host. Boot the NixOS live ISO and set the SSD in
# hosts/homelab-5900x-01/disko-config.nix first (steps in its default.nix):
# just install-homelab-5900x-01 10.0.x.y
install-homelab-5900x-01 IP EXTRA="/home/nh/.local/state/homelab-5900x-01-extra":
    nix run nixpkgs#nixos-anywhere -- \
        --extra-files {{EXTRA}} \
        --flake .#homelab-5900x-01 \
        root@{{IP}}
