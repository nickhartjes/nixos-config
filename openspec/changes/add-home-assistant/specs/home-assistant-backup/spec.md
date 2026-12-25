# Spec Delta

## Purpose

Off-box backup and restore of the home automation controller and the radio and
fabric state it depends on, so that losing homelab-n100-04 doesn't mean re-pairing
every device.

## ADDED Requirements

### Requirement: Nightly Home Assistant backup
Home Assistant SHALL make an automatic backup every night that includes its database and is encrypted with a key kept outside this repository and outside the host.

#### Scenario: Backup is created
- **WHEN** the nightly backup time has passed
- **THEN** a new encrypted backup from that night exists in Home Assistant's backup directory

### Requirement: Radio and fabric state is backed up
The Zigbee2MQTT data (network key, coordinator backup, device database), the Matter server data (fabric credentials) and the OTBR data (Thread dataset) SHALL be backed up nightly as an archive encrypted before it leaves the host.

#### Scenario: Archive contents
- **WHEN** the nightly archive is decrypted
- **THEN** it contains the Zigbee2MQTT, Matter server and OTBR data directories

#### Scenario: Archive is unreadable without the key
- **WHEN** someone with bucket access but without the decryption key downloads the archive
- **THEN** they can't read the network keys or fabric credentials

### Requirement: Backups are stored off the box
Both backups SHALL be copied nightly to an S3 bucket dedicated to home backups. The bucket SHALL NOT be shared with velomo's data. The host's key SHALL be able to write and delete objects but not delete the bucket.

#### Scenario: Off-box copy
- **WHEN** the nightly backup job finishes
- **THEN** that night's Home Assistant backup and state archive are in the bucket

### Requirement: Retention
Off-box copies SHALL be kept for 30 days and then deleted. Home Assistant SHALL keep its last 7 backups locally.

#### Scenario: Old copies pruned
- **WHEN** the backup job runs and the bucket has copies older than 30 days
- **THEN** those copies are deleted and newer ones are kept

### Requirement: Backup failures are reported
A failed backup job SHALL send a Slack message. If no backup succeeds within 26 hours, including when the job didn't run at all, an alert SHALL fire. The job SHALL fail if Home Assistant's newest backup is older than 26 hours.

#### Scenario: Upload fails
- **WHEN** the copy to S3 fails
- **THEN** a Slack message names the failed unit

#### Scenario: Job never runs
- **WHEN** the host is down or the timer doesn't fire for more than 26 hours
- **THEN** the healthchecks.io check alerts

#### Scenario: Home Assistant stopped making backups
- **WHEN** the job runs and the newest Home Assistant backup is older than 26 hours
- **THEN** the job fails and reports it

### Requirement: Restore is documented and tested
A written restore procedure SHALL bring up a working controller on a fresh host from the bucket alone, using the Home Assistant backup key and the archive decryption key. The procedure SHALL be exercised once before this change is considered done.

#### Scenario: Restore drill
- **WHEN** the procedure is followed on a scratch instance with the latest backup
- **THEN** Home Assistant starts with the original users, integrations and automations, and Zigbee2MQTT starts with the original network key and device list
