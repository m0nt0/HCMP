#!/usr/bin/env bash
# Licensed 2-node mirror lab (doc/plan.md §12): imphc-discovery (NODE1) + imphc-node2 (NODE2),
# each behind its own Web Gateway (52773 / 52774), mirror IMPHCMIR, IMPHC installed on both.
# Needs: docker login containers.intersystems.com, and .iriskey/iris.key (ARM64 Ubuntu container key).
# Throwaway lab: no durable %SYS, `docker rm -f` loses everything.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IMG=containers.intersystems.com/intersystems/irishealth:2026.3
GW=containers.intersystems.com/intersystems/webgateway:2026.3
cd "$REPO_ROOT"
[ -f .iriskey/iris.key ] || { echo "missing .iriskey/iris.key"; exit 1; }

docker network create imphc >/dev/null 2>&1 || true

start_node() { # container hostname superserver-port gateway-name gateway-port gateway-config-dir
  docker run -d --name "$1" --hostname "$2" --network imphc $3 -v "$REPO_ROOT/.iriskey:/external/key" \
    "$IMG" --key /external/key/iris.key >/dev/null
  docker run -d --name "$4" --network imphc -p "$5:80" -v "$REPO_ROOT/$6:/webgateway-config" \
    -e ISC_CSP_INI_FILE=/webgateway-config/CSP.ini -e ISC_CSP_CONF_FILE=/webgateway-config/CSP.conf "$GW" >/dev/null
}
start_node imphc-discovery imphc-discovery "-p 1972:1972" imphc-webgateway 52773 scripts/webgateway
start_node imphc-node2 imphc-node2 "" imphc-webgateway2 52774 scripts/webgateway-node2
# Spare, deliberately NOT mirrored: target for async join/promote tests (M16, tests/api/mirror_test.py)
start_node imphc-node3 imphc-node3 "" imphc-webgateway3 52775 scripts/webgateway-node3

for c in imphc-discovery imphc-node2 imphc-node3; do
  until docker exec "$c" iris qlist 2>/dev/null | grep -q running; do sleep 3; done
  # local lab credentials: _SYSTEM / sys, mirror service on
  docker exec -i "$c" iris session iris -U %SYS <<'EOF'
for u="_SYSTEM","SuperUser","Admin" { kill p  set p("Password")="sys",p("ChangePassword")=0,p("PasswordNeverExpires")=1  do ##class(Security.Users).Modify(u,.p) }
kill p set p("Enabled")=1 do ##class(Security.Services).Modify("%Service_Mirror",.p)
halt
EOF
  IMPHC_CONTAINER=$c bash scripts/load.sh
  IMPHC_CONTAINER=$c bash scripts/deploy-frontend.sh
done

docker exec -i imphc-discovery iris session iris -U %SYS <<'EOF'
set mi("UseSSL")=0,mi("ECPAddress")="imphc-discovery",mi("MirrorAddress")="imphc-discovery",mi("AgentAddress")="imphc-discovery"
set sc=##class(SYS.Mirror).CreateNewMirrorSet("IMPHCMIR","NODE1",.mi) write "create mirror: ",$s(sc=1:"OK",1:$SYSTEM.Status.GetErrorText(sc)),!
halt
EOF
sleep 10
docker exec -i imphc-node2 iris session iris -U %SYS <<'EOF'
set li("ECPAddress")="imphc-node2",li("MirrorAddress")="imphc-node2",li("AgentAddress")="imphc-node2"
set sc=##class(SYS.Mirror).JoinMirrorAsFailoverMember("IMPHCMIR","NODE2","IRIS","imphc-discovery",2188,.li) write "join mirror: ",$s(sc=1:"OK",1:$SYSTEM.Status.GetErrorText(sc)),!
halt
EOF
echo "NODE1 http://localhost:52773/imphc/index.html   NODE2 http://localhost:52774/imphc/index.html"
