# Spec Delta

## Purpose

The homelab's home automation controller: where it runs, which networks it reaches,
which device protocols it controls, and how people reach it at home and away.

## ADDED Requirements

### Requirement: Controller runs unattended on an always-on host
Home Assistant SHALL run on homelab-n100-04. It SHALL start at boot and restart after a crash without anyone logging in, and its state SHALL survive container recreation and host reboots.

#### Scenario: Host reboot
- **WHEN** homelab-n100-04 reboots
- **THEN** Home Assistant, the MQTT broker, Zigbee2MQTT and the Matter server are running again within 5 minutes with their devices, entities and automations unchanged

#### Scenario: Container crash
- **WHEN** the Home Assistant process exits unexpectedly
- **THEN** it is restarted automatically

### Requirement: Controller is on the IoT VLAN for discovery
The host SHALL have an interface on VLAN 30 that Home Assistant uses for mDNS, SSDP, Matter and Thread. The host SHALL NOT use VLAN 30 for its default route.

#### Scenario: Device discovery
- **WHEN** a discoverable device (e.g. a Cast or Shelly device) is on VLAN 30
- **THEN** Home Assistant lists it under discovered integrations

#### Scenario: Host traffic stays off the IoT VLAN
- **WHEN** the host resolves or reaches an internet address
- **THEN** the traffic leaves through the existing LAN uplink, not VLAN 30

### Requirement: IoT VLAN exposure is limited to controller ports
On the VLAN 30 interface, the host SHALL accept new inbound connections only on the ports Home Assistant and its device protocols need (HTTP 8123, mDNS, SSDP, Matter). SSH, Docker-published ports and the support stacks SHALL be unreachable from VLAN 30.

#### Scenario: SSH from an IoT device
- **WHEN** a host on VLAN 30 connects to homelab-n100-04 on port 22
- **THEN** the connection is refused or dropped

#### Scenario: Support stack from an IoT device
- **WHEN** a host on VLAN 30 connects to Grafana, zot, Beszel or the MQTT broker
- **THEN** the connection is refused or dropped

### Requirement: Zigbee through the network coordinator
Zigbee devices SHALL be controlled through Zigbee2MQTT using the Zigbee SLZB-06 over Ethernet, and SHALL appear in Home Assistant through MQTT discovery. The MQTT broker SHALL require authentication and SHALL NOT listen on VLAN 30 or the LAN.

#### Scenario: Pairing a Zigbee device
- **WHEN** pairing is enabled in Zigbee2MQTT and a Zigbee device is put in pairing mode
- **THEN** the device joins and its entities appear in Home Assistant

#### Scenario: Anonymous MQTT client
- **WHEN** a client connects to the broker without valid credentials
- **THEN** the connection is rejected

### Requirement: Matter devices over Wi-Fi and Thread
Home Assistant SHALL commission and control Matter devices over Wi-Fi and over Thread, including devices shared from another Matter controller (multi-admin) that sit on a Thread network formed by a third-party border router on VLAN 30.

#### Scenario: Wi-Fi Matter device
- **WHEN** a Matter-over-Wi-Fi device on VLAN 30 is commissioned with its pairing code
- **THEN** it is controllable from Home Assistant

#### Scenario: Device shared from tado
- **WHEN** a tado X device is shared to Home Assistant with a pairing code from the tado app
- **THEN** Home Assistant controls it over tado's Thread network, through tado's border router

### Requirement: Own Thread network
Home Assistant SHALL be able to run its own Thread network through the second SLZB-06 acting as a border router, for Thread devices that aren't tied to a vendor's border router.

#### Scenario: Thread device on the controller's network
- **WHEN** a Matter-over-Thread device is commissioned and Home Assistant's Thread network is the preferred one
- **THEN** the device joins that network and stays controllable after a host reboot

### Requirement: Remote access through a tunnel
Home Assistant SHALL be reachable at https://ha.hartj.es through a Cloudflare Tunnel. No inbound port SHALL be opened on the home router. Home Assistant SHALL see the real client address of tunnelled requests, so login bans hit the client and not the tunnel.

#### Scenario: Companion app away from home
- **WHEN** the companion app on mobile data opens https://ha.hartj.es
- **THEN** it logs in and receives state updates and push notifications

#### Scenario: Repeated failed logins
- **WHEN** a client fails to log in through the tunnel more than the configured threshold
- **THEN** that client's IP is banned and other clients are unaffected

### Requirement: Remote access is protected beyond a password
Every Home Assistant user SHALL have TOTP multi-factor authentication. Requests to the public hostname from outside the allowed countries SHALL be blocked at Cloudflare before they reach the tunnel.

#### Scenario: Login with a stolen password
- **WHEN** someone enters a valid username and password without the TOTP code
- **THEN** login fails

#### Scenario: Request from a blocked country
- **WHEN** a request for ha.hartj.es comes from outside the allowed countries
- **THEN** Cloudflare blocks it and nothing reaches the host

### Requirement: Admin interfaces stay private
The Zigbee2MQTT and OTBR web interfaces SHALL be reachable over the tailnet only, never through the tunnel or from VLAN 30 or the LAN.

#### Scenario: Zigbee2MQTT UI over the tailnet
- **WHEN** a tailnet device opens the Zigbee2MQTT frontend
- **THEN** it loads

#### Scenario: Zigbee2MQTT UI from elsewhere
- **WHEN** the same port is opened from VLAN 30, the LAN or the public hostname
- **THEN** it is unreachable
