#!/usr/bin/env bash
# Build dist/HCMP.xml: the single-XML installer (doc/install.md). Steps: build the frontend, generate %ZHCMP.Web.Assets, then in a
# throwaway IRIS container import src/%ZHCMP + the assets class, compile, and have %ZHCMP.Install.Boot embed an export of every %ZHCMP class in the one bootstrap class HCMPBoot.Install (src/HCMPBoot), exported as the ONE XML.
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
python3 "$REPO_ROOT/scripts/gen-assets.py" "$REPO_ROOT/frontend/dist" "$TMP/%ZHCMP.Web.Assets.cls"

[ -f "$KEY_DIR/iris.key" ] || { echo "missing $KEY_DIR/iris.key (set HCMP_KEY_DIR)" >&2; exit 1; }
docker run -d --name "$C" -v "$KEY_DIR:/external/key" "$IMG" --key /external/key/iris.key >/dev/null
# bounded wait: if IRIS dies (bad key, image) fail instead of looping forever
for i in $(seq 100); do docker exec "$C" iris qlist 2>/dev/null | grep -q running && break; [ "$(docker inspect -f '{{.State.Running}}' "$C")" = true ] || { docker logs "$C" 2>&1 | tail -3 >&2; exit 1; }; sleep 3; done
docker exec "$C" iris qlist | grep -q running
docker exec -u root "$C" mkdir -p /tmp/b/src /tmp/b/out
docker cp "$REPO_ROOT/src/%ZHCMP/." "$C:/tmp/b/src"
docker cp "$TMP/%ZHCMP.Web.Assets.cls" "$C:/tmp/b/src/"
docker cp "$REPO_ROOT/preload/HCMPBoot/Install.cls" "$C:/tmp/b/HCMPBoot.Install.cls"
docker exec -u root "$C" chown -R irisowner:irisowner /tmp/b
# 1. The build instance is set up like a dev instance (bootstrap with an empty payload = infrastructure + installer template, then the
# %ZHCMP sources, which land in the database HCMP). Compile only (no Setup): the build instance is not the target.
# 2. %ZHCMP.Install.Boot writes the bootstrap class with every %ZHCMP class exported into its payload; that ONE class is exported
# to dist/HCMP.xml (loaded without compiling, so its projection does not run here).
docker exec -i "$C" iris session iris -U %SYS <<'EOT'
set sc = $SYSTEM.OBJ.Load("/tmp/b/HCMPBoot.Install.cls", "ck")
if $SYSTEM.Status.IsError(sc) { do $SYSTEM.OBJ.DisplayError(sc) halt }
set sc = $SYSTEM.OBJ.ImportDir("/tmp/b/src", "*.cls", "ckp", .err, 1)
if $SYSTEM.Status.IsError(sc) { do $SYSTEM.OBJ.DisplayError(sc) halt }
set sc = ##class(%ZHCMP.Install.Boot).Write("/tmp/b/out/Boot.cls")
if $SYSTEM.Status.IsError(sc) { do $SYSTEM.OBJ.DisplayError(sc) halt }
set sc = $SYSTEM.OBJ.Load("/tmp/b/out/Boot.cls", "k")
if $SYSTEM.Status.IsError(sc) { do $SYSTEM.OBJ.DisplayError(sc) halt }
set sc = $SYSTEM.OBJ.Export("HCMPBoot.Install.CLS", "/tmp/b/out/HCMP.xml")
if $SYSTEM.Status.IsError(sc) { do $SYSTEM.OBJ.DisplayError(sc) halt }
write "EXPORT OK",!
halt
EOT
mkdir -p "$REPO_ROOT/dist"
docker cp "$C:/tmp/b/out/HCMP.xml" "$REPO_ROOT/dist/HCMP.xml"
test -s "$REPO_ROOT/dist/HCMP.xml"
echo "dist/HCMP.xml  $(wc -c < "$REPO_ROOT/dist/HCMP.xml") bytes (one class: HCMPBoot.Install, payload = every %ZHCMP class)"
shasum -a 256 "$REPO_ROOT/dist/HCMP.xml"
