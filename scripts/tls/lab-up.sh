#!/usr/bin/env bash
# 3-node TLS lab (doc/plan.md 15.19): imphc-t1 / t2 / t3, each IRIS + Web Gateway (imphc-tN-gw) on docker net `imphc`.
# Gateway http 5280N, https 5281N (host ports); https is Apache mod_ssl with the node cert from .tls/ (scripts/tls/gen-certs.sh).
# Certs/keys are copied into each instance at <mgr>/certs (node.pem / node.key = that node's cert, ca.pem).
# The mirror is NOT created here: tests/api/tls_test.py does that through the IMPHC API (SSL create/join).
# Throwaway lab: `docker rm -f imphc-t1 imphc-t2 imphc-t3 imphc-t1-gw imphc-t2-gw imphc-t3-gw` removes it.
# NODES="3" starts only that node (re-create one). Needs iris.key in IMPHC_KEY_DIR (default <repo>/.iriskey).
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
IMG=containers.intersystems.com/intersystems/irishealth:2026.3
GW=containers.intersystems.com/intersystems/webgateway:2026.3
KEY_DIR="${IMPHC_KEY_DIR:-$REPO_ROOT/.iriskey}"
cd "$REPO_ROOT"
[ -f "$KEY_DIR/iris.key" ] || { echo "missing $KEY_DIR/iris.key"; exit 1; }
bash scripts/tls/gen-certs.sh
docker network create imphc >/dev/null 2>&1 || true

for n in ${NODES:-1 2 3}; do
  c=imphc-t$n
  gwd="$REPO_ROOT/.tls/gw-t$n"; mkdir -p "$gwd"
  sed "s/@IRIS@/$c/" scripts/tls/webgateway/CSP.ini.tmpl > "$gwd/CSP.ini"
  cp scripts/tls/webgateway/CSP.conf "$gwd/CSP.conf"
  cp ".tls/$c.pem" "$gwd/node.pem"; cp ".tls/$c.key" "$gwd/node.key"
  docker run -d --name "$c" --hostname "$c" --network imphc -v "$KEY_DIR:/external/key:ro" "$IMG" --key /external/key/iris.key >/dev/null
  docker run -d --name "$c-gw" --network imphc -p "5280$n:80" -p "5281$n:443" -v "$gwd:/webgateway-config" -v "$gwd:/tls:ro" \
    -e ISC_CSP_INI_FILE=/webgateway-config/CSP.ini -e ISC_CSP_CONF_FILE=/webgateway-config/CSP.conf "$GW" >/dev/null
done

for n in ${NODES:-1 2 3}; do
  c=imphc-t$n
  until docker exec "$c" iris qlist 2>/dev/null | grep -q running; do sleep 3; done
  docker exec -i "$c" iris session iris -U %SYS <<'EOT'
for u="_SYSTEM","SuperUser","Admin" { kill p  set p("Password")="sys",p("ChangePassword")=0,p("PasswordNeverExpires")=1  do ##class(Security.Users).Modify(u,.p) }
kill p set p("Enabled")=1 do ##class(Security.Services).Modify("%Service_Mirror",.p)
halt
EOT
  docker exec -u root "$c" mkdir -p /usr/irissys/mgr/certs
  docker cp ".tls/ca.pem" "$c:/usr/irissys/mgr/certs/ca.pem"
  docker cp ".tls/$c.pem" "$c:/usr/irissys/mgr/certs/node.pem"
  docker cp ".tls/$c.key" "$c:/usr/irissys/mgr/certs/node.key"
  docker exec -u root "$c" bash -c 'chown -R irisowner:irisowner /usr/irissys/mgr/certs; chmod 600 /usr/irissys/mgr/certs/node.key'
  IMPHC_CONTAINER=$c bash scripts/load.sh
  IMPHC_CONTAINER=$c bash scripts/deploy-frontend.sh
done
echo "t1 http://localhost:52801 https://localhost:52811 | t2 52802/52812 | t3 52803/52813 (self-signed: curl --cacert .tls/ca.pem)"
