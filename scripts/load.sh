#!/usr/bin/env bash
# Dev loop: copy src/IMPHC into the imphc-discovery container, import+compile everything
# in %SYS, then run/refresh the web application setup. See doc/plan.md §4.
# (Production installs use the single XML from scripts/build-installer.sh, doc/install.md; compiling IMPHC.Install.Projection
# already runs Setup, the explicit call below is just a harmless second idempotent run.)
set -euo pipefail

CONTAINER="${IMPHC_CONTAINER:-imphc-discovery}"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

docker exec -u root "$CONTAINER" rm -rf /tmp/imphc-src
docker cp "$REPO_ROOT/src/IMPHC" "$CONTAINER:/tmp/imphc-src"
docker exec -u root "$CONTAINER" chown -R irisowner:irisowner /tmp/imphc-src

docker exec -i "$CONTAINER" iris session iris -U %SYS <<'EOF'
set sc = $SYSTEM.OBJ.ImportDir("/tmp/imphc-src", "*.cls", "ck", .errorlog, 1)
if $SYSTEM.Status.IsError(sc) do $SYSTEM.OBJ.DisplayError(sc)
else  write "Import/compile OK",!
set sc = ##class(IMPHC.Install).Setup()
if $SYSTEM.Status.IsError(sc) do $SYSTEM.OBJ.DisplayError(sc)
else  write "IMPHC.Install.Setup OK",!
halt
EOF
