# Upstream mango plus a fix for a compositor crash (which ends the session):
# reloading a config whose monitor_rule disables a currently enabled output.
# The lid handling in home-manager's mangowc.nix does exactly that.
# Drop this once upstream fixes reapply_monitor_rules().
{mango}:
mango.overrideAttrs (old: {
  patches = (old.patches or []) ++ [./disable-output-on-reload.patch];
})
