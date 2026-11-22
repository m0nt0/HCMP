#!/usr/bin/env bash
# Dev loop: copy src/HCMP into the hcmp-discovery container, import+compile everything
# in %SYS, then run/refresh the web application setup. See doc/plan.md §4.
# (Production installs use the single XML from scripts/build-installer.sh, doc/install.md; compiling HCMP.Install.Projection
# already runs Setup, the explicit call below is just a harmless second idempotent run.)
set -euo pipefail

CONTAINER="${HCMP_CONTAINER:-hcmp-discovery}"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

docker exec -u root "$CONTAINER" rm -rf /tmp/hcmp-src
docker cp "$REPO_ROOT/src/HCMP" "$CONTAINER:/tmp/hcmp-src"
docker exec -u root "$CONTAINER" chown -R irisowner:irisowner /tmp/hcmp-src

docker exec -i "$CONTAINER" iris session iris -U %SYS <<'EOF'
set sc = $SYSTEM.OBJ.ImportDir("/tmp/hcmp-src", "*.cls", "ck", .errorlog, 1)
if $SYSTEM.Status.IsError(sc) do $SYSTEM.OBJ.DisplayError(sc)
else  write "Import/compile OK",!
set sc = ##class(HCMP.Install).Setup()
if $SYSTEM.Status.IsError(sc) do $SYSTEM.OBJ.DisplayError(sc)
else  write "HCMP.Install.Setup OK",!
halt
EOF
