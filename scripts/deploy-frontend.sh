#!/usr/bin/env bash
# Build the frontend and load it INTO IRIS as the generated class %ZHCMP.Web.Assets (doc/plan.md
# section 15.4 / 15.11); %ZHCMP.REST.Static serves it from the /hcmp web application. No files are
# copied into the csp directory. Run scripts/load.sh first (it loads %ZHCMP.REST.Static/%ZHCMP.Install).
set -euo pipefail

CONTAINER="${HCMP_CONTAINER:-hcmp-discovery}"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT="$(mktemp -d)/HCMP.Web.Assets.cls"

echo "Building frontend..."
(cd "$REPO_ROOT/frontend" && npm run build)
python3 "$REPO_ROOT/scripts/gen-assets.py" "$REPO_ROOT/frontend/dist" "$OUT"

echo "Loading assets into $CONTAINER ..."
docker cp "$OUT" "$CONTAINER:/tmp/HCMP.Web.Assets.cls"
docker exec -i "$CONTAINER" iris session iris -U %SYS <<'EOT'
set sc = $SYSTEM.OBJ.Load("/tmp/HCMP.Web.Assets.cls", "ckp")
if $SYSTEM.Status.IsError(sc) do $SYSTEM.OBJ.DisplayError(sc)
set sc = ##class(%ZHCMP.Install).Setup()
if $SYSTEM.Status.IsError(sc) do $SYSTEM.OBJ.DisplayError(sc)
else  write "%ZHCMP.Install.Setup OK",!
halt
EOT
rm -rf "$(dirname "$OUT")"
