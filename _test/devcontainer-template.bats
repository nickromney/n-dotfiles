#!/usr/bin/env bats
# The devcontainer template reaches SSH keys through the host's agent and never mounts them.

setup() {
  TEMPLATE="$BATS_TEST_DIRNAME/../templates/devcontainer-mise/devcontainer.json"
}

@test "devcontainer template: known_hosts is the only thing mounted from ~/.ssh, and it is read-only" {
  run python3 - "$TEMPLATE" <<'PY'
import json, sys
mounts = [dict(part.partition("=")[::2] for part in mount.split(",")) for mount in json.load(open(sys.argv[1]))["mounts"]]
home = "${localEnv:HOME}${localEnv:USERPROFILE}"
binds = {mount["source"]: mount for mount in mounts if mount["type"] == "bind"}
assert set(binds) == {f"{home}/.ssh/known_hosts", f"{home}/.gitconfig"}, binds
assert all("readonly" in mount for mount in binds.values()), binds
assert binds[f"{home}/.ssh/known_hosts"]["target"] == "/etc/ssh/ssh_known_hosts", binds
PY
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
}
