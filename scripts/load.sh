#!/usr/bin/env bash
# Dev loop: copy src/%ZHCMP into the hcmp-discovery container, make sure the infrastructure exists (database HCMP, namespace HCMP,
# the three %ALL mappings: done by the bootstrap class HCMPBoot.Install, which removes itself again), then import+compile
# everything and run/refresh the web application setup. See doc/plan.md §4.
# (Production installs use the single XML from scripts/build-installer.sh, doc/install.md.)
set -euo pipefail

CONTAINER="${HCMP_CONTAINER:-hcmp-discovery}"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

docker exec -u root "$CONTAINER" rm -rf /tmp/hcmp-src
docker cp "$REPO_ROOT/src/%ZHCMP" "$CONTAINER:/tmp/hcmp-src"
docker cp "$REPO_ROOT/src/HCMPBoot/Install.cls" "$CONTAINER:/tmp/HCMPBoot.Install.cls"
docker exec -u root "$CONTAINER" chown -R irisowner:irisowner /tmp/hcmp-src /tmp/HCMPBoot.Install.cls

docker exec -i "$CONTAINER" iris session iris -U %SYS <<'EOF'
// empty payload: only the infrastructure (and the installer template) is created
set sc = $SYSTEM.OBJ.Load("/tmp/HCMPBoot.Install.cls", "ck")
if $SYSTEM.Status.IsError(sc) do $SYSTEM.OBJ.DisplayError(sc) halt
set sc = $SYSTEM.OBJ.ImportDir("/tmp/hcmp-src", "*.cls", "ckp", .errorlog, 1)
if $SYSTEM.Status.IsError(sc) do $SYSTEM.OBJ.DisplayError(sc)
else  write "Import/compile OK",!
set sc = ##class(%ZHCMP.Install).Setup()
if $SYSTEM.Status.IsError(sc) do $SYSTEM.OBJ.DisplayError(sc)
else  write "%ZHCMP.Install.Setup OK",!
halt
EOF
