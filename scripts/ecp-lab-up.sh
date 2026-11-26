#!/usr/bin/env bash
# 2-node ECP lab: hcmp-ecp1 data server (host port 52811), hcmp-ecp2 application server (52812), HCMP on both.
# Memory is capped per node (the Docker VM is small). Rerunnable: existing containers are kept.
# Usage: [KEY_DIR=/path/to/dir-with-iris.key] bash scripts/ecp-lab-up.sh
# Tear down: docker rm -f hcmp-ecp{1,2} hcmp-ecp{1,2}-gwc   (never rm -rf a mounted DB directory)
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
KEY_DIR="${KEY_DIR:-$REPO_ROOT/.iriskey}"
[ -f "$KEY_DIR/iris.key" ] || KEY_DIR=/Users/monto/src/staging/IMHC/.iriskey  # fresh worktree: key dir lives in the main repo
IMG=containers.intersystems.com/intersystems/irishealth:2026.3
GW=containers.intersystems.com/intersystems/webgateway:2026.3
LAB="$HOME/.hcmp-lab"; mkdir -p "$LAB/ecp-merge"
printf '[config]\nglobals=0,0,256,0,0,0\nroutines=64\ngmheap=65536\n' > "$LAB/ecp-merge/merge.cpf"
docker network create hcmp >/dev/null 2>&1 || true
[ -x "$REPO_ROOT/frontend/node_modules/.bin/tsc" ] || (cd "$REPO_ROOT/frontend" && npm ci --silent)

for i in 1 2; do
  c="hcmp-ecp$i"
  if ! docker inspect "$c" >/dev/null 2>&1; then
    docker run -d --name "$c" --hostname "$c" --network hcmp --network-alias "$c-gw" -p "5281$i:80" \
      -v "$KEY_DIR:/external/key:ro" -v "$LAB/ecp-merge:/merge" -e ISC_CPF_MERGE_FILE=/merge/merge.cpf "$IMG" --key /external/key/iris.key >/dev/null
    mkdir -p "$LAB/$c-gwc"
    sed "s/^Ip_Address=.*/Ip_Address=127.0.0.1/" "$REPO_ROOT/scripts/webgateway/CSP.ini" > "$LAB/$c-gwc/CSP.ini"
    cp "$REPO_ROOT/scripts/webgateway/CSP.conf" "$LAB/$c-gwc/CSP.conf"
    docker run -d --name "$c-gwc" --network "container:$c" -v "$LAB/$c-gwc:/webgateway-config" \
      -e ISC_CSP_INI_FILE=/webgateway-config/CSP.ini -e ISC_CSP_CONF_FILE=/webgateway-config/CSP.conf "$GW" >/dev/null
  fi
done
for i in 1 2; do
  c="hcmp-ecp$i"
  until docker exec "$c" iris qlist 2>/dev/null | grep -q running; do sleep 3; done
  docker exec -i "$c" iris session iris -U %SYS <<'EOT'
for u="_SYSTEM","SuperUser","Admin" { kill p  set p("Password")="sys",p("ChangePassword")=0,p("PasswordNeverExpires")=1  do ##class(Security.Users).Modify(u,.p) }
halt
EOT
  HCMP_CONTAINER=$c bash "$REPO_ROOT/scripts/load.sh"
  HCMP_CONTAINER=$c bash "$REPO_ROOT/scripts/deploy-frontend.sh"
done
echo "data server http://localhost:52811/hcmp/index.html  app server http://localhost:52812/hcmp/index.html"
