#!/usr/bin/env bash
# 3-node mirror lab for the initial-copy tests (doc/plan.md 15.18): ${P}-c1 primary, ${P}-c2 failover backup,
# ${P}-c3 async; gateways ${P}-cN-gw on host ports BASE_PORT..BASE_PORT+2. Mirror name COPYMIR, HCMP on all three.
# SHARED=1 mounts one docker volume ${P}-share at /share on all three (stands in for an NFS share: tests/api/mirror_share_test.py).
# Usage: [IRIS_TAG=2026.3] [PREFIX=hcmp] [BASE_PORT=52805] [SHARED=1] [KEY_DIR=/path/to/dir-with-iris.key] bash scripts/mirror-lab-up.sh
# Tear down: docker rm -f ${P}-c{1,2,3} ${P}-c{1,2,3}-gw [; docker volume rm ${P}-share]   (never rm -rf a mounted DB directory)
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
P="${PREFIX:-hcmp}"; BASE="${BASE_PORT:-52805}"; KEY_DIR="${KEY_DIR:-$REPO_ROOT/.iriskey}"
IMG=containers.intersystems.com/intersystems/irishealth:${IRIS_TAG:-2026.3}
GW=containers.intersystems.com/intersystems/webgateway:2026.3
[ -f "$KEY_DIR/iris.key" ] || { echo "missing $KEY_DIR/iris.key"; exit 1; }
CFG="$(mktemp -d)"
docker network create hcmp >/dev/null 2>&1 || true
VOL=(); [ "${SHARED:-0}" = 1 ] && VOL=(-v "$P-share:/share")

for i in 1 2 3; do
  mkdir -p "$CFG/c$i"
  sed "s/^Ip_Address=.*/Ip_Address=$P-c$i/" "$REPO_ROOT/scripts/webgateway/CSP.ini" > "$CFG/c$i/CSP.ini"
  cp "$REPO_ROOT/scripts/webgateway/CSP.conf" "$CFG/c$i/CSP.conf"
  docker run -d --name "$P-c$i" --hostname "$P-c$i" --network hcmp -v "$KEY_DIR:/external/key:ro" ${VOL[@]+"${VOL[@]}"} "$IMG" --key /external/key/iris.key >/dev/null
  docker run -d --name "$P-c$i-gw" --network hcmp -p "$((BASE + i - 1)):80" -v "$CFG/c$i:/webgateway-config" \
    -e ISC_CSP_INI_FILE=/webgateway-config/CSP.ini -e ISC_CSP_CONF_FILE=/webgateway-config/CSP.conf "$GW" >/dev/null
done

for i in 1 2 3; do
  c="$P-c$i"
  until docker exec "$c" iris qlist 2>/dev/null | grep -q running; do sleep 3; done
  [ "${SHARED:-0}" = 1 ] && docker exec -u root "$c" chown irisowner:irisowner /share
  docker exec -i "$c" iris session iris -U %SYS <<'EOT'
for u="_SYSTEM","SuperUser","Admin" { kill p  set p("Password")="sys",p("ChangePassword")=0,p("PasswordNeverExpires")=1  do ##class(Security.Users).Modify(u,.p) }
kill p set p("Enabled")=1 do ##class(Security.Services).Modify("%Service_Mirror",.p)
halt
EOT
  [ -x "$REPO_ROOT/frontend/node_modules/.bin/tsc" ] || (cd "$REPO_ROOT/frontend" && npm ci --silent)  # fresh worktree
  HCMP_CONTAINER=$c bash "$REPO_ROOT/scripts/load.sh"
  HCMP_CONTAINER=$c bash "$REPO_ROOT/scripts/deploy-frontend.sh"
done

docker exec -i "$P-c1" iris session iris -U %SYS <<EOT
set mi("UseSSL")=0,mi("ECPAddress")="$P-c1",mi("MirrorAddress")="$P-c1",mi("AgentAddress")="$P-c1"
set sc=##class(SYS.Mirror).CreateNewMirrorSet("COPYMIR","NODE1",.mi) write "create mirror: ",\$s(sc=1:"OK",1:\$SYSTEM.Status.GetErrorText(sc)),!
halt
EOT
sleep 10
docker exec -i "$P-c2" iris session iris -U %SYS <<EOT
set li("ECPAddress")="$P-c2",li("MirrorAddress")="$P-c2",li("AgentAddress")="$P-c2"
set sc=##class(SYS.Mirror).JoinMirrorAsFailoverMember("COPYMIR","NODE2","IRIS","$P-c1",2188,.li) write "join failover: ",\$s(sc=1:"OK",1:\$SYSTEM.Status.GetErrorText(sc)),!
halt
EOT
sleep 10
docker exec -i "$P-c3" iris session iris -U %SYS <<EOT
set li("ECPAddress")="$P-c3",li("MirrorAddress")="$P-c3",li("AgentAddress")="$P-c3"
set sc=##class(SYS.Mirror).JoinMirrorAsAsyncMember("COPYMIR","NODE3","IRIS","$P-c1",2188,0,.li) write "join async: ",\$s(sc=1:"OK",1:\$SYSTEM.Status.GetErrorText(sc)),!
halt
EOT
echo "c1 http://localhost:$BASE/hcmp/index.html  c2 :$((BASE+1))  c3 :$((BASE+2))"
