# Home Assistant (openspec/changes/add-home-assistant). Runs on host networking
# so it sees VLAN 30 (IoT, configuration.nix) directly, which mDNS, SSDP and
# Matter need. Containers for Home Assistant, Zigbee2MQTT and the Matter server:
# they move fast and upstream ships the images, and the NixOS module for Home
# Assistant would need every UI-added integration's dependencies in Nix.
# Mosquitto is native.
#
# Reach it at:
#   https://ha.hartj.es            the tunnel (cloudflared below), app and browser
#   http://homelab-n100-04:8123    the tailnet
#   http://<vlan30-ip>:8123        IoT devices (Cast fetches media from here)
#   http://homelab-n100-04:8080    Zigbee2MQTT's frontend, tailnet only
#
# Each part that needs a secret or a hardware address waits for it, so this
# module deploys before the tunnel, the bucket or the Zigbee coordinator exist.
#
# Backups (home-assistant-backup below): Home Assistant's own encrypted
# automatic backup (set up in the UI, the key is in the password manager), plus
# an age-encrypted archive of the Zigbee2MQTT and Matter server state, both
# copied to the home-backup bucket. Restore: HOME-ASSISTANT.md.
#
# Thread: Home Assistant's own border router (otbr below) on the second
# SLZB-06M over USB, plus the existing ones (tado-bridge-x, Google), reached
# through the RA routes vlan30 accepts.
{
  config,
  lib,
  pkgs,
  ...
}: let
  iotIf = "vlan30";

  # The Zigbee SLZB-06, in coordinator mode on VLAN 30, e.g.
  # "tcp://10.0.30.20:6638" (its DHCP reservation). null until it's set up:
  # without it Zigbee2MQTT would only crash-loop.
  zigbeeCoordinator = "tcp://10.0.30.79:6638"; # SLZB-06M Zigbee; reserve 10.0.30.79 for MAC c0:49:ef:01:33:bf in UniFi
  # Matches the coordinator firmware: "ember" (EmberZNet) or "zstack".
  zigbeeAdapter = "ember";

  # The Thread SLZB-06M: SMLIGHT's "Matter-over-Thread" (OpenThread RCP)
  # firmware, radio mode "Thread to remote OTBR", connection mode USB. Its
  # firmware speaks 460800 baud without hardware flow control (SMLIGHT's
  # firmware catalog and Thread guide). null disables the border router.
  threadRadio = "/dev/serial/by-id/usb-SMLIGHT_SMLIGHT_SLZB-06M_fe4d0c8cfea5ed11830be8a32981d5c7-if00-port0";
  otbrRestPort = 8081; # unauthenticated; dropped in the raw table except on lo
  homekitPort = 21064;
  # Home Assistant's address on the IoT VLAN (vlan30, DHCP reservation in UniFi).
  haIotAddress = "10.0.30.92";

  # Pinned by digest. Updates are a reviewed bump, after a manual Home
  # Assistant backup (Settings → System → Backups → Back up now).
  images = {
    home-assistant = "ghcr.io/home-assistant/home-assistant:2026.12.4@sha256:c3df3045f5b54ba0d889fe0f584284fb0c0feb249e2cfd93c1908e831d6cbfea";
    zigbee2mqtt = "ghcr.io/koenkk/zigbee2mqtt:2.14.4@sha256:c8148d9f81561af71078b4d74515911748366c32ca6e8a722923b6d2e53ec76a";
    # The Open Home Foundation's matter.js server, the drop-in successor of
    # python-matter-server (whose images stopped in 2025).
    matter-server = "ghcr.io/matter-js/matterjs-server:1.6.2@sha256:586a52ccca1f6818f852751c0df6668a5111fc25384bb24478a27b566b994dbb";
    # Home Assistant's OTBR app (same binaries) with standalone start scripts,
    # since the official app only runs under the Supervisor.
    otbr = "ghcr.io/ownbee/hass-otbr-docker:d8945fd@sha256:70bdba58d5194bebbb66fdb8700e664009f50bd5cd887dec70f9640fafee3797";
    frigate = "ghcr.io/blakeblackshear/frigate:0.18.4@sha256:8fb6d291e58e6ace8bf597a88090b54a4227f01f52573f3c7aec421e3de9821b";
  };

  haDir = "/var/lib/home-assistant";
  z2mDir = "/var/lib/zigbee2mqtt";
  matterDir = "/var/lib/matter-server";
  otbrDir = "/var/lib/otbr";
  frigateDir = "/var/lib/frigate";

  secret = name: ../../secrets/homelab-n100-04/${name}.age;
  has = name: builtins.pathExists (secret name);
  secretPath = name: config.age.secrets."homelab-n100-04/${name}".path;

  tunnelReady = has "ha-tunnel.env";
  mqttReady = has "mqtt-homeassistant-password" && has "mqtt-zigbee2mqtt-password";
  zigbeeReady = mqttReady && zigbeeCoordinator != null;
  backupReady = has "ha-backup-s3.env";
  healthcheckReady = has "ha-backup-healthcheck-url";
  frigateReady = mqttReady && has "mqtt-frigate-password" && has "frigate-camera-huis-url";

  # Frigate's web UI and API, unauthenticated (its internal port 5000), on
  # loopback only: Home Assistant's Frigate integration uses
  # http://127.0.0.1:5055; from elsewhere, an SSH tunnel. (Port 5000 on the
  # host is taken.) Frigate runs on Docker's bridge, so it reaches Mosquitto
  # on a separate listener, frigateMqttPort, which only the frigate user may
  # use; docker0 is a trusted firewall interface, every other one is closed.
  frigatePort = 5055;
  frigateMqttPort = 1884;

  # ---- Home Assistant config. configuration.yaml is seeded once and is then
  # Home Assistant's (and yours). nix/ is there for packages Nix may own later.
  #
  # The reverse-proxy settings are NOT here: since 2026.8 the HTTP server is
  # configured in the UI only (Settings → System → Network → HTTP server), and
  # an `http:` block in YAML is imported once as a pending change, then
  # ignored. Set there: reverse proxy (X-Forwarded-For) on, trusted proxies
  # 127.0.0.1 and ::1 (cloudflared on loopback, so bans hit the real client),
  # IP ban on, 5 login attempts. Save, then confirm within 5 minutes or Home
  # Assistant reverts it.
  haConfigSeed = pkgs.writeText "configuration.yaml" ''
    # Seeded by hosts/homelab-n100-04/home-assistant.nix on first start only.
    default_config:

    homeassistant:
      packages: !include_dir_named nix

    frontend:
      themes: !include_dir_merge_named themes

    automation: !include automations.yaml
    script: !include scripts.yaml
    scene: !include scenes.yaml
  '';

  # Nix-owned Home Assistant packages in nix/, rewritten on every switch.
  # Electricity prices for today and tomorrow (EnergyZero, all-in incl. VAT),
  # as an attribute for the price graphs on the dashboards. Tomorrow's prices
  # appear around 13:00; until then that call fails and the list holds today.
  haEnergyPrices = pkgs.writeText "energy_prices.yaml" ''
    template:
      - triggers:
          - trigger: homeassistant
            event: start
          - trigger: time_pattern
            minutes: "/15"
        actions:
          - action: energyzero.get_energy_prices
            continue_on_error: true
            data:
              config_entry: "{{ config_entry_id('sensor.electricity_price_current_market_price') }}"
              incl_vat: true
              price_type: all_in
              start: "{{ today_at().strftime('%Y-%m-%d %H:%M:%S') }}"
              end: "{{ (today_at() + timedelta(hours=23, minutes=59)).strftime('%Y-%m-%d %H:%M:%S') }}"
            response_variable: today
          - action: energyzero.get_energy_prices
            continue_on_error: true
            data:
              config_entry: "{{ config_entry_id('sensor.electricity_price_current_market_price') }}"
              incl_vat: true
              price_type: all_in
              start: "{{ (today_at() + timedelta(days=1)).strftime('%Y-%m-%d %H:%M:%S') }}"
              end: "{{ (today_at() + timedelta(days=1, hours=23, minutes=59)).strftime('%Y-%m-%d %H:%M:%S') }}"
            response_variable: tomorrow
        sensor:
          - name: Stroomprijzen
            unique_id: energyzero_all_in_prices_today_tomorrow
            icon: mdi:chart-bar
            unit_of_measurement: "€/kWh"
            state: "{{ states('sensor.electricity_price_current_all_in_price') }}"
            attributes:
              today: >-
                {{ (today.prices if today is defined and today.prices is defined else [])
                   | map(attribute='price') | map('round', 4) | list }}
              tomorrow: >-
                {{ (tomorrow.prices if tomorrow is defined and tomorrow.prices is defined else [])
                   | map(attribute='price') | map('round', 4) | list }}
              start_today: "{{ today_at().isoformat() }}"
  '';

  # card-mod as a frontend module, not only a dashboard resource, so the
  # Frosted Glass theme also styles the sidebar, Settings and dialogs. Both
  # card-mod and the theme are installed through the Marketplace (HACS).
  haFrontend = pkgs.writeText "frontend.yaml" ''
    frontend:
      extra_module_url:
        - /local/community/lovelace-card-mod/card-mod.js
  '';

  # Frigate: object detection (person, car, ...) for the G3 camera (camera
  # huis), which has no smart detection of its own. Detection only: UniFi
  # Protect keeps recording. Frigate reads the Medium RTSPS stream through its
  # go2rtc restream, decodes it with QuickSync (VAAPI fails on the N100) and
  # runs SSDLite MobileNet on the iGPU with OpenVINO. Events go to Home
  # Assistant over MQTT (the Frigate integration). {FRIGATE_*} values come
  # from the environment file docker-frigate's preStart writes.
  frigateConfig = pkgs.writeText "config.yml" ''
    mqtt:
      enabled: true
      host: host.docker.internal
      port: ${toString frigateMqttPort}
      user: frigate
      password: "{FRIGATE_MQTT_PASSWORD}"
    auth:
      enabled: false
    detectors:
      ov:
        type: openvino
        device: GPU
    model:
      width: 300
      height: 300
      input_tensor: nhwc
      input_pixel_format: bgr
      path: /openvino-model/ssdlite_mobilenet_v2.xml
      labelmap_path: /openvino-model/coco_91cl_bkgr.txt
    ffmpeg:
      hwaccel_args: preset-intel-qsv-h264
    go2rtc:
      streams:
        huis: "{FRIGATE_HUIS_URL}"
    record:
      enabled: false
    snapshots:
      enabled: true
      retain:
        default: 7
    cameras:
      huis:
        ffmpeg:
          inputs:
            - path: rtsp://127.0.0.1:8554/huis
              input_args: preset-rtsp-restream
              roles: [detect]
        detect:
          enabled: true
          width: 1024
          height: 576
          fps: 5
        objects:
          track: [person, car, bicycle, cat, dog]
  '';

  # HomeKit bridge: what Apple Home sees. Explicit list, so new devices don't
  # appear in Apple Home by themselves; the NAS, UniFi and PC plugs are
  # deliberately left out (switching those cuts power to a server or the
  # network). The iPhone reaches the bridge on the IoT VLAN: advertise_ip is
  # Home Assistant's address there (its DHCP reservation in UniFi), port
  # homekitPort is open on vlan30 only. mDNS between the phone's VLAN and IoT
  # comes from UniFi's mDNS reflector.
  haHomekit = pkgs.writeText "homekit.yaml" ''
    homekit:
      - name: Thuis
        port: ${toString homekitPort}
        advertise_ip: ${haIotAddress}
        filter:
          include_entities:
            - switch.keuken_ledstrip
            - switch.kerstverlichting_1
            - switch.schuur_stekker
            - binary_sensor.keuken_aanwezigheid_presence
            - binary_sensor.schuur_beweging_motion
            - sensor.schuur_beweging_temperature
        entity_config:
          switch.keuken_ledstrip:
            name: Keuken ledstrip
            type: outlet
          switch.kerstverlichting_1:
            name: Kerstverlichting
            type: outlet
          switch.schuur_stekker:
            name: Schuur lamp
            type: outlet
          binary_sensor.keuken_aanwezigheid_presence:
            name: Keuken aanwezigheid
          binary_sensor.schuur_beweging_motion:
            name: Schuur beweging
          sensor.schuur_beweging_temperature:
            name: Schuur temperatuur
  '';

  # ---- Zigbee2MQTT. Seeded once: Zigbee2MQTT writes device state and the
  # generated network key back into it. What Nix owns (broker, coordinator,
  # frontend) comes in through ZIGBEE2MQTT_CONFIG_* environment overrides.
  z2mConfigSeed = pkgs.writeText "configuration.yaml" ''
    version: 5
    homeassistant:
      enabled: true
    mqtt:
      base_topic: zigbee2mqtt
      server: mqtt://127.0.0.1:1883
      user: zigbee2mqtt
    serial:
      port: ${toString zigbeeCoordinator}
      adapter: ${zigbeeAdapter}
    frontend:
      enabled: true
      port: 8080
    advanced:
      network_key: GENERATE
      pan_id: GENERATE
      ext_pan_id: GENERATE
  '';

  # ---- Backups. Runs as root: it stops and starts the containers.
  # The state archive is encrypted to nh's two framework-13 SSH keys (kept in
  # sync with secrets/secrets.nix), so this host can't read its own archives.
  archiveRecipients = pkgs.writeText "ha-archive-recipients" ''
    ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPh1wLUOuMwH9tCGCRnEJ4lPqex1Ss2aaag6TKc/3hlD nick@hartj.es
    ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAILLBdQCyD8xsKKy5UIUfKS7l+Fl5RQ9yIMR3wGOfL90+ nick@hartj.es
  '';
  backupScript = pkgs.writeShellScript "home-assistant-backup.sh" ''
    set -euo pipefail
    umask 077
    export PATH=${lib.makeBinPath [pkgs.coreutils pkgs.findutils pkgs.gnutar pkgs.age pkgs.rclone pkgs.curl pkgs.systemd]}
    : "''${HA_BACKUP_BUCKET:?HA_BACKUP_BUCKET missing from the env file}"
    # All remote settings come from RCLONE_CONFIG_DST_* in the env file.
    export RCLONE_CONFIG=/dev/null
    dst="dst:$HA_BACKUP_BUCKET/home-assistant"

    echo "--- Home Assistant backups"
    # Home Assistant makes its own backup at 04:00 (UI setting). No backup in
    # the last 26 hours means that stopped, which is a failure here too.
    if [ -z "$(find ${haDir}/backups -maxdepth 1 -name '*.tar' -mmin -1560 2>/dev/null)" ]; then
      echo "no Home Assistant backup newer than 26 hours in ${haDir}/backups" >&2
      exit 1
    fi
    # copy adds and never deletes: a wiped backups/ doesn't wipe the bucket.
    rclone copy --stats-one-line --stats 0 ${haDir}/backups "$dst/ha/" --include '*.tar'

    echo "--- radio and fabric state"
    # Zigbee network key and coordinator backup, Matter fabric credentials,
    # the Thread network's dataset (losing it means re-pairing Thread devices).
    # Stopped for the copy so the files are consistent; Zigbee2MQTT writes its
    # coordinator backup on stop. Zigbee devices keep their bindings meanwhile.
    # The OTBR is NOT stopped: a restarted border router can lose the OMR
    # prefix to another border router on the mesh, which leaves every Matter
    # device unreachable (2026-12-30). Its settings change rarely, so a live
    # copy is fine.
    units=()
    for u in docker-zigbee2mqtt.service docker-matter-server.service; do
      if systemctl is-active --quiet "$u"; then units+=("$u"); fi
    done
    dirs=()
    for d in ${z2mDir} ${matterDir} ${otbrDir}; do
      if [ -d "$d" ]; then dirs+=("''${d#/}"); fi
    done
    if [ ''${#dirs[@]} -gt 0 ]; then
      archive=$(mktemp)
      trap 'rm -f "$archive"; [ ''${#units[@]} -eq 0 ] || systemctl start "''${units[@]}"' EXIT
      [ ''${#units[@]} -eq 0 ] || systemctl stop "''${units[@]}"
      tar -C / -cf - "''${dirs[@]}" | age -R ${archiveRecipients} > "$archive"
      [ ''${#units[@]} -eq 0 ] || systemctl start "''${units[@]}"
      units=()
      rclone copyto --stats-one-line --stats 0 "$archive" "$dst/state/state-$(date -u +%Y-%m-%dT%H%M%SZ).tar.age"
    fi

    echo "--- retention: 30 days"
    rclone delete --min-age 30d "$dst/"
    rclone lsl "$dst/"

    ${lib.optionalString healthcheckReady ''
      printf 'url = "%s"\n' "$(cat "$CREDENTIALS_DIRECTORY/healthcheck")" |
        curl --config - --fail --silent --show-error --retry 3 --max-time 30 >/dev/null
    ''}
  '';
in {
  age.secrets = lib.mkMerge [
    (lib.mkIf tunnelReady {
      "homelab-n100-04/ha-tunnel.env" = {
        file = secret "ha-tunnel.env";
        owner = "root";
        mode = "400";
      };
    })
    (lib.mkIf mqttReady {
      "homelab-n100-04/mqtt-homeassistant-password" = {
        file = secret "mqtt-homeassistant-password";
        owner = "mosquitto";
        mode = "400";
      };
      "homelab-n100-04/mqtt-zigbee2mqtt-password" = {
        file = secret "mqtt-zigbee2mqtt-password";
        owner = "mosquitto";
        mode = "400";
      };
    })
    (lib.mkIf backupReady {
      "homelab-n100-04/ha-backup-s3.env" = {
        file = secret "ha-backup-s3.env";
        owner = "root";
        mode = "400";
      };
    })
    (lib.mkIf frigateReady {
      "homelab-n100-04/mqtt-frigate-password" = {
        file = secret "mqtt-frigate-password";
        owner = "mosquitto";
        mode = "400";
      };
      "homelab-n100-04/frigate-camera-huis-url" = {
        file = secret "frigate-camera-huis-url";
        owner = "root";
        mode = "400";
      };
    })
    (lib.mkIf healthcheckReady {
      "homelab-n100-04/ha-backup-healthcheck-url" = {
        file = secret "ha-backup-healthcheck-url";
        owner = "root";
        mode = "400";
      };
    })
  ];

  systemd.tmpfiles.rules =
    [
      "d ${haDir} 0750 root root - -"
      "d ${haDir}/nix 0755 root root - -"
      # The empty mount point the old read-only http.yaml mount left behind.
      "r ${haDir}/nix/http.yaml"
      "C+ ${haDir}/nix/energy_prices.yaml 0644 root root - ${haEnergyPrices}"
      "C+ ${haDir}/nix/homekit.yaml 0644 root root - ${haHomekit}"
      "C+ ${haDir}/nix/frontend.yaml 0644 root root - ${haFrontend}"
      "d ${haDir}/themes 0755 root root - -"
      "d ${haDir}/backups 0750 root root - -"
      # C and f only act when the file is missing: these are seeds.
      "C ${haDir}/configuration.yaml 0640 root root - ${haConfigSeed}"
      "f ${haDir}/automations.yaml 0640 root root - []"
      "f ${haDir}/scripts.yaml 0640 root root -"
      "f ${haDir}/scenes.yaml 0640 root root -"
      # The matter.js server image runs as uid 1000.
      "d ${matterDir} 0750 1000 1000 - -"
      "d ${otbrDir} 0750 root root - -"
    ]
    ++ lib.optionals zigbeeReady [
      "d ${z2mDir} 0750 root root - -"
      "C ${z2mDir}/configuration.yaml 0640 root root - ${z2mConfigSeed}"
    ]
    ++ lib.optionals frigateReady [
      "d ${frigateDir} 0750 root root - -"
      "d ${frigateDir}/config 0750 root root - -"
      "d ${frigateDir}/media 0750 root root - -"
      # Nix owns Frigate's config: changes made in its UI are lost on switch.
      "C+ ${frigateDir}/config/config.yml 0640 root root - ${frigateConfig}"
    ];

  # ---- Firewall. On the IoT VLAN, only what Home Assistant needs: its web
  # port (Cast devices fetch TTS/media from it, device webhooks) and UDP.
  # Matter must not be filtered by UDP port: devices advertise their own ports
  # over mDNS and the controller uses an ephemeral one (matter.js server's
  # docs/os_requirements.md). UDP on this host is mDNS/SSDP/Matter and
  # tailscaled's WireGuard, which authenticates every packet. No SSH, no
  # MQTT, no support stacks here; Docker-published ports are dropped by the
  # DOCKER-USER guard for anything but bridges, lo and tailscale0.
  networking.firewall.interfaces.${iotIf} = {
    # 8123: Home Assistant; homekitPort: the HomeKit bridge (Apple Home).
    allowedTCPPorts = [8123 homekitPort];
    allowedUDPPortRanges = [
      {
        from = 1;
        to = 65535;
      }
    ];
  };
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [8123] ++ lib.optionals zigbeeReady [8080];

  # A stateful firewall forgets a UDP flow after 30/120 s by default, which
  # drops the reports battery-powered Matter devices send every few minutes.
  # Upstream's advice: at least 3700 s for both (os_requirements.md).
  boot.kernelModules = ["nf_conntrack"];
  boot.kernel.sysctl = {
    "net.netfilter.nf_conntrack_udp_timeout" = 3700;
    "net.netfilter.nf_conntrack_udp_timeout_stream" = 3700;
    # A border router forwards between wpan0 (Thread) and vlan30, so IPv6
    # forwarding is on. The cost (matter.js server's os_requirements.md): the
    # kernel then skips RFC 4191 reachability probing, so a route to another
    # border router's Thread network (tado's) fails over more slowly when that
    # router goes away. Our own Thread network is unaffected: it's local.
    # networkd processes RA itself, so vlan30 keeps learning routes.
    "net.ipv6.conf.all.forwarding" = lib.mkForce (
      if threadRadio != null
      then 1
      else 0
    );
  };

  # Thread <-> IoT VLAN forwarding. OTBR adds its own ip6tables chains at the
  # top of FORWARD, but a Docker restart puts the DOCKER-USER jump back in
  # front of them, and the guard there (components/nixos/virtualization/
  # docker.nix) drops new connections that don't come from a bridge, lo or
  # the tailnet. Hand wpan0 traffic back to FORWARD so OTBR's chains decide.
  #
  # The OTBR REST API has no auth and the image hardcodes
  # `--rest-listen-address ::`. Tailscale's ts-input chain accepts everything
  # on tailscale0 before nixos-fw runs, so a per-interface allow list cannot
  # close it. Drop it in the raw table, which runs before both; only HA on
  # loopback needs it. Each rule is deleted first so a firewall reload does
  # not stack duplicates.
  networking.firewall.extraCommands = lib.mkIf (threadRadio != null) (lib.mkAfter ''
    for ipt in iptables ip6tables; do
      $ipt -t raw -D PREROUTING ! -i lo -p tcp --dport ${toString otbrRestPort} -j DROP 2>/dev/null || true
      $ipt -t raw -I PREROUTING ! -i lo -p tcp --dport ${toString otbrRestPort} -j DROP
    done
    for dir in -i -o; do
      ip6tables -D DOCKER-USER $dir wpan0 -j RETURN 2>/dev/null || true
      ip6tables -I DOCKER-USER $dir wpan0 -j RETURN
    done
  '');
  networking.firewall.extraStopCommands = lib.mkIf (threadRadio != null) ''
    for ipt in iptables ip6tables; do
      $ipt -t raw -D PREROUTING ! -i lo -p tcp --dport ${toString otbrRestPort} -j DROP 2>/dev/null || true
    done
  '';

  # ---- MQTT, for Zigbee2MQTT. Loopback only; everything that uses it runs
  # on this host.
  services.mosquitto = lib.mkIf mqttReady {
    enable = true;
    listeners = [
      {
        address = "127.0.0.1";
        port = 1883;
        users = {
          homeassistant = {
            passwordFile = secretPath "mqtt-homeassistant-password";
            acl = ["readwrite #"];
          };
          zigbee2mqtt = {
            passwordFile = secretPath "mqtt-zigbee2mqtt-password";
            acl = ["readwrite #"];
          };
        };
      }
    ]
    ++ lib.optional frigateReady {
      # For Frigate on Docker's bridge (see frigatePort). All addresses,
      # since docker0 may not exist yet when Mosquitto starts; the firewall
      # only lets docker0 reach it.
      address = "0.0.0.0";
      port = frigateMqttPort;
      users.frigate = {
        passwordFile = secretPath "mqtt-frigate-password";
        acl = ["readwrite frigate/#"];
      };
    };
  };

  # ---- Containers
  virtualisation.oci-containers.containers =
    {
      home-assistant = {
        image = images.home-assistant;
        autoStart = true;
        environment.TZ = "Europe/Amsterdam";
        volumes = [
          "${haDir}:/config"
        ];
        extraOptions = ["--network=host" "--memory=2g"];
      };

      matter-server = {
        image = images.matter-server;
        autoStart = true;
        environment = {
          TZ = "Europe/Amsterdam";
          # Home Assistant connects to ws://127.0.0.1:5580/ws; nothing else may.
          LISTEN_ADDRESS = "127.0.0.1";
          PRIMARY_INTERFACE = iotIf;
        };
        volumes = ["${matterDir}:/data"];
        extraOptions = ["--network=host" "--memory=512m"];
      };
    }
    // lib.optionalAttrs (threadRadio != null) {
      # Privileged with host networking, as upstream requires: it creates
      # wpan0, sets routes, and manages ip6tables chains and ipsets. NAT64 is
      # off (vlan30 has no default route; Matter devices don't need IPv4
      # internet). The REST API (Home Assistant's OTBR integration,
      # http://127.0.0.1:8081) listens on all addresses, but the firewall
      # drops it in the raw table on every interface but lo (see the firewall
      # section: tailscale0 cannot be closed in nixos-fw). The web UI is off.
      otbr = {
        image = images.otbr;
        autoStart = true;
        environment = {
          TZ = "Europe/Amsterdam";
          DEVICE = "/dev/ttyOTBR";
          BAUDRATE = "460800";
          FLOW_CONTROL = "0";
          BACKBONE_IF = iotIf;
          FIREWALL = "1";
          NAT64 = "0";
          OTBR_REST_PORT = toString otbrRestPort;
          OTBR_WEB = "0";
          OTBR_WEB_PORT = "8082";
          OTBR_WEB_INTERFACE = "127.0.0.1";
          AUTOFLASH_FIRMWARE = "0";
          OTBR_LOG_LEVEL = "notice";
        };
        volumes = ["${otbrDir}:/data/thread"];
        extraOptions = [
          "--network=host"
          "--privileged"
          "--memory=256m"
          "--device=${toString threadRadio}:/dev/ttyOTBR"
        ];
      };
    }
    // lib.optionalAttrs frigateReady {
      frigate = {
        image = images.frigate;
        autoStart = true;
        environment.TZ = "Europe/Amsterdam";
        # FRIGATE_MQTT_PASSWORD and FRIGATE_HUIS_URL, written by preStart below.
        environmentFiles = ["/run/frigate/frigate.env"];
        volumes = [
          "${frigateDir}/config:/config"
          "${frigateDir}/media:/media/frigate"
        ];
        ports = ["127.0.0.1:${toString frigatePort}:5000"];
        extraOptions = [
          "--device=/dev/dri/renderD128"
          "--shm-size=256m"
          "--tmpfs=/tmp/cache:size=500m"
          "--memory=2g"
          "--add-host=host.docker.internal:host-gateway"
        ];
      };
    }
    // lib.optionalAttrs zigbeeReady {
      zigbee2mqtt = {
        image = images.zigbee2mqtt;
        autoStart = true;
        environment = {
          TZ = "Europe/Amsterdam";
          # The seed exists, so no onboarding page on 0.0.0.0:8080.
          Z2M_ONBOARD_NO_SERVER = "1";
          ZIGBEE2MQTT_CONFIG_MQTT_SERVER = "mqtt://127.0.0.1:1883";
          ZIGBEE2MQTT_CONFIG_MQTT_USER = "zigbee2mqtt";
          ZIGBEE2MQTT_CONFIG_SERIAL_PORT = zigbeeCoordinator;
          ZIGBEE2MQTT_CONFIG_SERIAL_ADAPTER = zigbeeAdapter;
          ZIGBEE2MQTT_CONFIG_FRONTEND_ENABLED = "true";
          ZIGBEE2MQTT_CONFIG_FRONTEND_PORT = "8080";
        };
        # The MQTT password, written by preStart below.
        environmentFiles = ["/run/zigbee2mqtt/mqtt.env"];
        volumes = ["${z2mDir}:/app/data"];
        extraOptions = ["--network=host" "--memory=512m"];
      };
    };

  # Other border routers on the mesh (a Google/Nest hub) also publish an OMR
  # prefix. Whichever router publishes first wins, so after an OTBR restart
  # the devices could move to the other router's prefix. Home Assistant's
  # Matter server then keeps dialling the old addresses and every Thread
  # device goes unavailable. Publishing ours at medium preference makes it win
  # over the default low. The setting doesn't survive a restart: set it on
  # every start. Never fails the unit.
  systemd.services.docker-otbr = lib.mkIf (threadRadio != null) {
    postStart = ''
      (
        # ot-ctl ends lines with CRLF.
        ot() { ${config.virtualisation.docker.package}/bin/docker exec otbr ot-ctl "$@" 2>/dev/null | tr -d '\r'; }
        for _ in $(seq 1 60); do
          if ot br state | grep -qx running; then
            prefix=$(ot br omrprefix | sed -n 's/^Local: //p')
            if [ -n "$prefix" ] && ot br omrconfig custom "$prefix" med | grep -q Done; then
              echo "OMR prefix $prefix published at medium preference"
              exit 0
            fi
          fi
          sleep 5
        done
        echo "could not set the OMR prefix preference" >&2
      ) || true
    '';
  };

  systemd.services.docker-zigbee2mqtt = lib.mkIf zigbeeReady {
    after = ["mosquitto.service"];
    wants = ["mosquitto.service"];
    # The broker reads the plain password file; Zigbee2MQTT needs it as an
    # environment variable. Keep it out of the unit and argv.
    preStart = lib.mkBefore ''
      install -d -m 0700 /run/zigbee2mqtt
      ( umask 077; printf 'ZIGBEE2MQTT_CONFIG_MQTT_PASSWORD=%s\n' \
          "$(cat ${secretPath "mqtt-zigbee2mqtt-password"})" > /run/zigbee2mqtt/mqtt.env )
    '';
  };

  systemd.services.docker-frigate = lib.mkIf frigateReady {
    after = ["mosquitto.service"];
    wants = ["mosquitto.service"];
    preStart = lib.mkBefore ''
      install -d -m 0700 /run/frigate
      ( umask 077; printf 'FRIGATE_MQTT_PASSWORD=%s\nFRIGATE_HUIS_URL=%s\n' \
          "$(cat ${secretPath "mqtt-frigate-password"})" \
          "$(cat ${secretPath "frigate-camera-huis-url"})" > /run/frigate/frigate.env )
    '';
  };

  # ---- Remote access: https://ha.hartj.es. Remotely managed tunnel: the
  # hostname → http://127.0.0.1:8123 mapping is in the Cloudflare dashboard.
  # No Cloudflare Access (the companion app can't log in through it); a WAF
  # rule blocks countries outside NL, and every user has TOTP.
  systemd.services.ha-tunnel = lib.mkIf tunnelReady {
    description = "Cloudflare Tunnel for Home Assistant (ha.hartj.es)";
    after = ["network-online.target" "docker-home-assistant.service"];
    wants = ["network-online.target"];
    wantedBy = ["multi-user.target"];
    serviceConfig = {
      # TUNNEL_TOKEN comes from the env file; cloudflared reads it for `tunnel run`.
      ExecStart = "${pkgs.cloudflared}/bin/cloudflared tunnel --no-autoupdate run";
      EnvironmentFile = secretPath "ha-tunnel.env";
      DynamicUser = true;
      Restart = "always";
      RestartSec = "10s";
      NoNewPrivileges = true;
      ProtectSystem = "strict";
      ProtectHome = true;
      PrivateTmp = true;
      PrivateDevices = true;
      ProtectKernelTunables = true;
      ProtectControlGroups = true;
      RestrictNamespaces = true;
      LockPersonality = true;
      MemoryDenyWriteExecute = true;
      RestrictAddressFamilies = ["AF_INET" "AF_INET6" "AF_UNIX"];
      CapabilityBoundingSet = "";
    };
  };

  # ---- Nightly backup off the box, 04:30 (after Home Assistant's own at 04:00).
  systemd.services.home-assistant-backup = lib.mkIf backupReady {
    description = "Home Assistant backups and radio/fabric state → home-backup bucket";
    after = ["docker.service"];
    onFailure = ["home-assistant-backup-notify.service"];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = backupScript;
      EnvironmentFile = secretPath "ha-backup-s3.env";
      LoadCredential = lib.optional healthcheckReady "healthcheck:${secretPath "ha-backup-healthcheck-url"}";
      TimeoutStartSec = "1h";
    };
  };
  systemd.timers.home-assistant-backup = lib.mkIf backupReady {
    description = "Nightly Home Assistant backup off the box";
    wantedBy = ["timers.target"];
    timerConfig = {
      OnCalendar = "04:30";
      Persistent = true;
      RandomizedDelaySec = "10m";
    };
  };
  # Same shape as homelab-um773-01's pgbackrest-notify@: a Slack message.
  systemd.services.home-assistant-backup-notify = lib.mkIf backupReady {
    description = "Notify Slack of a failed Home Assistant backup";
    serviceConfig = {
      Type = "oneshot";
      LoadCredential = "webhook:${secretPath "alertmanager-slack-url"}";
    };
    path = [pkgs.curl pkgs.jq];
    script = ''
      set -euo pipefail
      payload=$(jq -n '{text: "Home Assistant backup failed on homelab-n100-04. Inspect journalctl -u home-assistant-backup"}')
      # Keep the webhook out of argv and the journal.
      printf 'url = "%s"\n' "$(cat "$CREDENTIALS_DIRECTORY/webhook")" |
        curl --config - --fail --silent --show-error --retry 3 --max-time 30 \
          -H 'Content-Type: application/json' --data "$payload"
    '';
  };
}
