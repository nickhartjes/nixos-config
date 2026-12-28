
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

# Deploy homelab-um773-01 (production host: doco-cd, the velomo stacks, the Alloy agent)
deploy-velomo:
    just deploy homelab-um773-01

# Build on the Framework and activate on WSL over its Tailscale connection.
# TARGET can be the MagicDNS name or the WSL node's Tailscale IP.
deploy-wsl TARGET="wsl-t3":
    just deploy wsl-t3 --target-host nh@{{TARGET}}

# Build nickhartjes.nl and publish it on homelab-n100-02 (hosts/homelab-n100-02/sites.nix).
# Builds both designs (SITE_DIRECTION=trace and =boxes) into
# /var/www/nickhartjes.nl/{trace,boxes}/; Caddy serves whichever `current`
# points at, so a deploy never changes the chosen design. Switch with
# `just nickhartjes-design boxes`. Each build goes through `npm run test:pii`
# (check, build, PII gate), never a bare `npm run build`. Refuses a dirty tree
# (the footer names the commit) unless ALLOW_DIRTY=1. status.json is not part
# of the site: hartzner-status-fetch writes it outside the root, so --delete
# never touches it.
deploy-nickhartjes-nl SITE="~/projects/personal/nickhartjes.nl" HOST="homelab-n100-02":
    #!/usr/bin/env bash
    set -euo pipefail
    site="{{SITE}}"
    cd "${site/#\~/$HOME}"
    if [ -n "$(git status --porcelain)" ] && [ "${ALLOW_DIRTY:-}" != 1 ]; then
        echo "$(pwd) has uncommitted changes; commit them or set ALLOW_DIRTY=1" >&2
        exit 1
    fi
    [ -d node_modules ] || npm ci
    for dir in trace boxes; do
        rm -rf dist
        SITE_DIRECTION="$dir" npm run test:pii
        test -f dist/index.html || { echo "dist/index.html missing ($dir)" >&2; exit 1; }
        if [ -e dist/status.json ]; then
            echo "dist/status.json exists: sample status data must not ship" >&2
            exit 1
        fi
        # _headers is for static hosts; Caddy sets those headers itself.
        rsync -az --delete --mkpath --chmod=D755,F644 --exclude=_headers dist/ "{{HOST}}:/var/www/nickhartjes.nl/$dir/"
    done
    # First deploy: start on trace. Never moves an existing choice.
    ssh "{{HOST}}" 'cd /var/www/nickhartjes.nl && { [ -L current ] || ln -s trace current; }'
    echo "Published $(git rev-parse --short HEAD) to {{HOST}}:/var/www/nickhartjes.nl (serving: $(ssh "{{HOST}}" readlink /var/www/nickhartjes.nl/current))"

# Choose the design nickhartjes.nl serves: trace or boxes. Without DESIGN, shows
# the current one. Swaps the `current` symlink atomically: no build, live at
# once, and the next deploy keeps it. Both designs stay at /design/<name>/.
nickhartjes-design DESIGN="" HOST="homelab-n100-02":
    #!/usr/bin/env bash
    set -euo pipefail
    root=/var/www/nickhartjes.nl
    case "{{DESIGN}}" in
        "") echo "nickhartjes.nl serves: $(ssh "{{HOST}}" readlink "$root/current")"; exit 0 ;;
        trace|boxes) ;;
        *) echo "DESIGN must be trace or boxes, got '{{DESIGN}}'" >&2; exit 1 ;;
    esac
    ssh "{{HOST}}" "cd $root && test -f {{DESIGN}}/index.html && ln -sfn {{DESIGN}} .current.new && mv -T .current.new current" \
        || { echo "{{DESIGN}} is not deployed on {{HOST}}; run just deploy-nickhartjes-nl first" >&2; exit 1; }
    echo "nickhartjes.nl now serves {{DESIGN}}"

# Publish the Rondigo coming-soon page (cycling-hub deploy/rondigo-coming-soon)
# on homelab-n100-02, served for rondigo.cc/.nl/.be/.de (.eu redirects). Runs
# the page's own check first; the check, README and sources stay behind.
deploy-rondigo-coming-soon SRC="~/projects/personal/cycling-hub/deploy/rondigo-coming-soon" HOST="homelab-n100-02":
    #!/usr/bin/env bash
    set -euo pipefail
    src="{{SRC}}"
    cd "${src/#\~/$HOME}"
    if [ -f check.py ]; then python3 -I check.py; fi
    for f in index.html nl/index.html en/index.html; do
        test -f "$f" || { echo "$f missing in $(pwd)" >&2; exit 1; }
    done
    rsync -az --delete --chmod=D755,F644 \
        --exclude=check.py --exclude=README.md --exclude='*.example' \
        --exclude=og.html --exclude=__pycache__ \
        --exclude=rondigo-headers.conf \
        ./ "{{HOST}}:/var/www/rondigo.cc/"
    echo "Published $(pwd) to {{HOST}}:/var/www/rondigo.cc"

# Watch the crawler's Chrome pool (hosts/homelab-n100-03/crawler.nix). CDP is
# open to homelab-um773-01 only, so this tunnels the four ports over SSH to
# localhost:9222-9225, lists each container's open tabs, and keeps the tunnel
# up until Ctrl-C. Then, in a local Chrome: chrome://inspect/#devices,
# Configure..., add localhost:9222 to localhost:9225, and "inspect" a tab for
# a live view. Look, don't click or type: the scraper drives those pages.
crawler-inspect HOST="100.93.153.84":
    #!/usr/bin/env bash
    set -euo pipefail
    # Check the host key against the one pinned in secrets/secrets.nix, so a
    # fresh laptop needs no known_hosts entry and no trust-on-first-use.
    key=$(sed -n 's/^ *homelab-n100-03 = "\(ssh-[^"]*\)";.*/\1/p' secrets/secrets.nix)
    [ -n "$key" ] || { echo "no homelab-n100-03 key in secrets/secrets.nix" >&2; exit 1; }
    kh=$(mktemp)
    echo "{{HOST}} $key" > "$kh"
    ssh -N -o ExitOnForwardFailure=yes -o UserKnownHostsFile="$kh" \
        -L 9222:127.0.0.1:9222 -L 9223:127.0.0.1:9223 \
        -L 9224:127.0.0.1:9224 -L 9225:127.0.0.1:9225 \
        nh@{{HOST}} &
    tunnel=$!
    trap 'kill $tunnel 2>/dev/null || true; rm -f "$kh"' EXIT
    trap 'exit 0' INT TERM
    for _ in $(seq 1 20); do
        curl -sf -o /dev/null http://127.0.0.1:9222/json/version && break
        kill -0 $tunnel 2>/dev/null || { echo "tunnel to {{HOST}} failed" >&2; exit 1; }
        sleep 0.5
    done
    for port in 9222 9223 9224 9225; do
        echo "== chromium-$((port - 9221)) (localhost:$port)"
        curl -sf "http://127.0.0.1:$port/json/list" \
            | jq -r '.[] | select(.type == "page") | "  \(.url)"' \
            || echo "  (no answer)"
    done
    echo
    echo "Tunnel is up. chrome://inspect/#devices -> Configure... -> add localhost:9222..9225."
    echo "Ctrl-C closes the tunnel."
    wait $tunnel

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

# Same for the Hetzner Cloud TURN relay. Usage: just install-hz-cloud-01 2.31.128.103
install-hz-cloud-01 IP EXTRA="/home/nh/.local/state/hz-cloud-01-extra":
    nix run nixpkgs#nixos-anywhere -- \
        --extra-files {{EXTRA}} \
        --flake .#hz-cloud-01 \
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
