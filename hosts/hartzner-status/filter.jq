# Re-validate status.json on homelab-n100-02 before it is published, so this
# host never serves more than the contract even if homelab-n100-04 sends more.
# Usage: jq --argjson allow '["homelab-n100-02", ...]' -f filter.jq
# Fails (non-zero) on a document that is not version 1 of lab "hartzner";
# inside a valid document every bad value becomes null and unknown keys,
# hosts and duplicates are dropped.

def iso: if type == "string" and test("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$") then . else null end;
def pct: if type == "number" and . >= 0 and . <= 100 then . else null end;
def count: if type == "number" and . >= 0 then floor else null end;
def bool: if type == "boolean" then . else null end;
def series: if type == "array" then map(pct | select(. != null)) | .[-24:] else [] end;

if type == "object" and .version == 1 and .lab == "hartzner" and (.generatedAt | iso) != null and (.hosts | type) == "array"
then {
  version: 1,
  lab: "hartzner",
  generatedAt: .generatedAt,
  hosts: (
    [.hosts[] | objects | select(.id as $id | $allow | index($id))]
    | reduce .[] as $h ([]; if any(.[]; .id == $h.id) then . else . + [$h] end)
    | map({
        id,
        online: (.online | bool),
        lastSeen: (.lastSeen | iso),
        uptimeSeconds: (.uptimeSeconds | count),
        cpuPercent: (.cpuPercent | pct),
        memPercent: (.memPercent | pct),
        cpu24h: (.cpu24h | series)
      })
  )
}
else error("not a Hartzner status v1 document")
end
