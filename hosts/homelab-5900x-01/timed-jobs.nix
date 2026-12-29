# Keeps the CI VM off the cores of cycling-hub-1 while that runner has a job, and only then.
#
# cycling-hub-1 takes cycling-hub's jobs that measure response times (label fietshub-timed,
# see cycling-hub-runner.nix). On 2026-12-29 a velomo build in the CI VM used 15 threads and
# took such a check over its limit: 100.6 ms of 100, against 40 to 60 ms without a build.
# The VM's CPUWeight does not prevent that, because two threads of one core share it. A
# fixed limit would take a quarter of the cores from every build all day, for a few minutes
# of measuring per round, so the VM has every core again as soon as the job is done.
#
# This unit looks from the host whether the runner has a job: GitHub's runner starts a
# Runner.Worker process for each one. The job itself is not asked and gets no rights here;
# it runs whatever is pushed to the repository. The limit is a cgroup setting of the VM's
# unit, so the VM keeps running. It never lasts longer than maxSeconds for one job, and
# stopping this unit, or its failing, gives the cores back.
{
  config,
  lib,
  pkgs,
  ...
}: let
  vmUnit = "microvm@ci-docker.service";
  runner = "cycling-hub-1";
  allCpus = "0-23";
  # Every core but 0-2 (threads 0-2 and 12-14), which are cycling-hub-1's.
  otherCpus = "3-11,15-23";
  maxSeconds = 15 * 60;

  systemctl = "${config.systemd.package}/bin/systemctl";
  # Runtime only: a reboot starts with every core.
  setCpus = cpus: "${systemctl} set-property --runtime ${vmUnit} AllowedCPUs=${cpus}";

  watch = pkgs.writeShellScript "ci-vm-timed-jobs" ''
    set -u
    procs=/sys/fs/cgroup/system.slice/github-runner-${runner}.service/cgroup.procs

    has_job() {
      local pid comm
      while read -r pid; do
        { read -r comm < "/proc/$pid/comm"; } 2>/dev/null || continue
        [ "$comm" = Runner.Worker ] && return 0
      done 2>/dev/null < "$procs"
      return 1
    }

    # free: no job. held: the VM is kept off. expired: the job took too long, cores back.
    state=free
    while :; do
      if has_job; then
        if [ "$state" = free ]; then
          ${setCpus otherCpus} || exit 1
          state=held since=$SECONDS
          echo "${runner} has a job: the CI VM is on ${otherCpus}"
        elif [ "$state" = held ] && [ $((SECONDS - since)) -ge ${toString maxSeconds} ]; then
          ${setCpus allCpus} || exit 1
          state=expired
          echo "The job runs longer than ${toString maxSeconds} s: the CI VM has every core again"
        fi
      elif [ "$state" != free ]; then
        ${setCpus allCpus} || exit 1
        state=free
        echo "${runner} is done: the CI VM has every core again"
      fi
      ${pkgs.coreutils}/bin/sleep 2
    done
  '';
in {
  systemd.services.ci-vm-timed-jobs = lib.mkIf (config.services.github-runners ? ${runner}) {
    description = "Keep the CI VM off the cores of ${runner} while it has a job";
    wantedBy = ["multi-user.target"];
    serviceConfig = {
      ExecStart = watch;
      # Also after a failure or a kill.
      ExecStopPost = setCpus allCpus;
      Restart = "always";
      RestartSec = 10;
    };
  };
}
