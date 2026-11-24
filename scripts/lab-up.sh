#!/usr/bin/env bash
# Licensed 2-node mirror lab (doc/plan.md §12): hcmp-discovery (NODE1) + hcmp-node2 (NODE2),
# each behind its own Web Gateway (52773 / 52774), mirror HCMPMIR, HCMP installed on both.
# Needs: docker login containers.intersystems.com, and .iriskey/iris.key (ARM64 Ubuntu container key).
# Throwaway lab: no durable %SYS, `docker rm -f` loses everything.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IMG=containers.intersystems.com/intersystems/irishealth:2026.3
GW=containers.intersystems.com/intersystems/webgateway:2026.3
cd "$REPO_ROOT"
KEY_DIR="${HCMP_KEY_DIR:-$REPO_ROOT/.iriskey}"
[ -f "$KEY_DIR/iris.key" ] || { echo "missing $KEY_DIR/iris.key (set HCMP_KEY_DIR)"; exit 1; }

docker network create hcmp >/dev/null 2>&1 || true

start_node() { # container hostname superserver-port gateway-name gateway-port gateway-config-dir
  # The gateway shares the IRIS container's network (like a web server on the same host): the member's mirror address
  # (<hostname>:80) reaches HCMP, as on a real install, so the primary auto-registers/installs mirror members. The IRIS
  # container also carries the gateway's name as an alias, so <gateway-name>:80 keeps working; ports are published here.
  docker run -d --name "$1" --hostname "$2" --network hcmp --network-alias "$4" $3 -p "$5:80" -v "$KEY_DIR:/external/key" \
    "$IMG" --key /external/key/iris.key >/dev/null
  # copy the gateway config out of the checkout: a lab started from a worktree must survive that worktree's removal
  local cfg="${HCMP_LAB_DIR:-$HOME/.hcmp-lab}/$4"; rm -rf "$cfg"; mkdir -p "$cfg"; cp "$REPO_ROOT/$6/"* "$cfg/"
  docker run -d --name "$4" --network "container:$1" -v "$cfg:/webgateway-config" \
    -e ISC_CSP_INI_FILE=/webgateway-config/CSP.ini -e ISC_CSP_CONF_FILE=/webgateway-config/CSP.conf "$GW" >/dev/null
}
start_node hcmp-discovery hcmp-discovery "-p 1972:1972" hcmp-webgateway 52773 scripts/webgateway
start_node hcmp-node2 hcmp-node2 "" hcmp-webgateway2 52774 scripts/webgateway-node2
# Spare, deliberately NOT mirrored: target for async join/promote tests (M16, tests/api/mirror_test.py)
start_node hcmp-node3 hcmp-node3 "" hcmp-webgateway3 52775 scripts/webgateway-node3

for c in hcmp-discovery hcmp-node2 hcmp-node3; do
  until docker exec "$c" iris qlist 2>/dev/null | grep -q running; do sleep 3; done
  # local lab credentials: _SYSTEM / sys, mirror service on
  docker exec -i "$c" iris session iris -U %SYS <<'EOF'
for u="_SYSTEM","SuperUser","Admin" { kill p  set p("Password")="sys",p("ChangePassword")=0,p("PasswordNeverExpires")=1  do ##class(Security.Users).Modify(u,.p) }
kill p set p("Enabled")=1 do ##class(Security.Services).Modify("%Service_Mirror",.p)
halt
EOF
  HCMP_CONTAINER=$c bash scripts/load.sh
  HCMP_CONTAINER=$c bash scripts/deploy-frontend.sh
done

docker exec -i hcmp-discovery iris session iris -U %SYS <<'EOF'
set mi("UseSSL")=0,mi("ECPAddress")="hcmp-discovery",mi("MirrorAddress")="hcmp-discovery",mi("AgentAddress")="hcmp-discovery"
set sc=##class(SYS.Mirror).CreateNewMirrorSet("HCMPMIR","NODE1",.mi) write "create mirror: ",$s(sc=1:"OK",1:$SYSTEM.Status.GetErrorText(sc)),!
halt
EOF
sleep 10
docker exec -i hcmp-node2 iris session iris -U %SYS <<'EOF'
set li("ECPAddress")="hcmp-node2",li("MirrorAddress")="hcmp-node2",li("AgentAddress")="hcmp-node2"
set sc=##class(SYS.Mirror).JoinMirrorAsFailoverMember("HCMPMIR","NODE2","IRIS","hcmp-discovery",2188,.li) write "join mirror: ",$s(sc=1:"OK",1:$SYSTEM.Status.GetErrorText(sc)),!
halt
EOF
echo "NODE1 http://localhost:52773/hcmp/index.html   NODE2 http://localhost:52774/hcmp/index.html"
