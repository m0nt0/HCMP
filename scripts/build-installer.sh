#!/usr/bin/env bash
# Build dist/HCMP.xml: the single-XML installer (doc/install.md). Steps: build the frontend, generate HCMP.Web.Assets, then in a
# throwaway IRIS container import src/HCMP + the assets class, compile, and $SYSTEM.OBJ.Export every HCMP.* class into ONE XML.
# Exported by IRIS itself (not hand-generated) so the XML is exactly what IRIS can Load; the container is removed afterwards.
# Env: HCMP_IMAGE (default irishealth:2026.3), HCMP_KEY_DIR (dir with iris.key, default <repo>/.iriskey), SKIP_FRONTEND=1 reuses frontend/dist.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IMG="${HCMP_IMAGE:-containers.intersystems.com/intersystems/irishealth:2026.3}"
KEY_DIR="${HCMP_KEY_DIR:-$REPO_ROOT/.iriskey}"
C="hcmp-build-$$"
TMP="$(mktemp -d)"
trap 'docker rm -f "$C" >/dev/null 2>&1 || true; rm -rf "$TMP"' EXIT

if [ -z "${SKIP_FRONTEND:-}" ]; then (cd "$REPO_ROOT/frontend" && npm run build); fi
python3 "$REPO_ROOT/scripts/gen-assets.py" "$REPO_ROOT/frontend/dist" "$TMP/HCMP.Web.Assets.cls"

[ -f "$KEY_DIR/iris.key" ] || { echo "missing $KEY_DIR/iris.key (set HCMP_KEY_DIR)" >&2; exit 1; }
docker run -d --name "$C" -v "$KEY_DIR:/external/key" "$IMG" --key /external/key/iris.key >/dev/null
# bounded wait: if IRIS dies (bad key, image) fail instead of looping forever
for i in $(seq 100); do docker exec "$C" iris qlist 2>/dev/null | grep -q running && break; [ "$(docker inspect -f '{{.State.Running}}' "$C")" = true ] || { docker logs "$C" 2>&1 | tail -3 >&2; exit 1; }; sleep 3; done
docker exec "$C" iris qlist | grep -q running
docker exec -u root "$C" mkdir -p /tmp/b/src /tmp/b/out
docker cp "$REPO_ROOT/src/HCMP/." "$C:/tmp/b/src"
docker cp "$TMP/HCMP.Web.Assets.cls" "$C:/tmp/b/src/"
docker exec -u root "$C" chown -R irisowner:irisowner /tmp/b
# Compile only (no Setup): the build instance is not the target. HCMP.Install.Projection would run Setup on compile, which is harmless here.
docker exec -i "$C" iris session iris -U %SYS <<'EOT'
set sc = $SYSTEM.OBJ.ImportDir("/tmp/b/src", "*.cls", "ck", .err, 1)
if $SYSTEM.Status.IsError(sc) { do $SYSTEM.OBJ.DisplayError(sc) halt }
set sc = $SYSTEM.OBJ.Export("HCMP.*.CLS", "/tmp/b/out/HCMP.xml")
if $SYSTEM.Status.IsError(sc) { do $SYSTEM.OBJ.DisplayError(sc) halt }
write "EXPORT OK",!
halt
EOT
mkdir -p "$REPO_ROOT/dist"
docker cp "$C:/tmp/b/out/HCMP.xml" "$REPO_ROOT/dist/HCMP.xml"
test -s "$REPO_ROOT/dist/HCMP.xml"
echo "dist/HCMP.xml  $(wc -c < "$REPO_ROOT/dist/HCMP.xml") bytes  $(grep -c '<Class ' "$REPO_ROOT/dist/HCMP.xml") classes"
shasum -a 256 "$REPO_ROOT/dist/HCMP.xml"
