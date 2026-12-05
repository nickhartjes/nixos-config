# The catalog cutover (velomo-rebuild change `catalog-rebuild-cutover`,
# docs/cutover.md there). The cutover script runs as root on this host and
# keeps its state under /var/lib/velomo-cutover:
#
#   override/<stack>.env  the last env file of each stack's .doco-cd.yaml; empty
#                         except on the night, when the script writes the
#                         settings it flips. Mounted read-only into doco-cd
#                         (doco.nix) at the same path, because doco-cd reads the
#                         env files from inside its own container.
#   maintenance/          mounted read-only into Caddy at /srv/maintenance
#                         (dealdodo/scraper infra/compose/auth.compose.yaml);
#                         while the script's flag file `on` exists, velomo.cc
#                         answers 503 with maintenance.html.
#   production/           the script's state and log for the production target.
#
# The script pauses deploys with `systemctl stop docker-doco-cd.service` and
# resumes them with `systemctl start docker-doco-cd.service` (a plain
# `docker stop` would be undone by the unit's restart policy). Do not deploy
# this host while deploys are paused: a switch that changes the doco-cd unit
# starts it again.
let
  root = "/var/lib/velomo-cutover";
in {
  systemd.tmpfiles.rules = [
    "d ${root} 0700 root root - -"
    "d ${root}/override 0755 root root - -"
    # `f` creates the file only when it is missing; it never empties a file the
    # script has written.
    "f ${root}/override/scraper.env 0644 root root - -"
    "f ${root}/override/frontend.env 0644 root root - -"
    "f ${root}/override/catalog.env 0644 root root - -"
    "d ${root}/maintenance 0755 root root - -"
    # A copy, not a link: Caddy's container cannot follow a link into /nix/store.
    # Kept in step with dealdodo/scraper infra/caddy/maintenance/maintenance.html.
    "C+ ${root}/maintenance/maintenance.html - - - - ${./maintenance.html}"
  ];
}
