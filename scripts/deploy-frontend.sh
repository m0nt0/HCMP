#!/usr/bin/env bash
# Build the frontend and deploy it as a real IRIS web application (doc/plan.md §4) — copies
# frontend/dist into the imphc-discovery container at IMPHC.Install's FrontendPhysicalPath and
# (re)registers the web application. Run scripts/load.sh first if IMPHC.Install.cls itself changed.
set -euo pipefail

CONTAINER="${IMPHC_CONTAINER:-imphc-discovery}"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PHYSICAL_PATH="/usr/irissys/csp/imphc"

echo "Building frontend..."
(cd "$REPO_ROOT/frontend" && npm run build)

echo "Deploying to $CONTAINER:$PHYSICAL_PATH ..."
docker exec -u root "$CONTAINER" rm -rf "$PHYSICAL_PATH"
docker exec -u root "$CONTAINER" mkdir -p "$PHYSICAL_PATH"
docker cp "$REPO_ROOT/frontend/dist/." "$CONTAINER:$PHYSICAL_PATH"
docker exec -u root "$CONTAINER" chown -R irisowner:irisowner "$PHYSICAL_PATH"

echo "Registering web application..."
docker exec -i "$CONTAINER" iris session iris -U %SYS <<'EOF'
set sc = ##class(IMPHC.Install).Setup()
if $SYSTEM.Status.IsError(sc) do $SYSTEM.OBJ.DisplayError(sc)
else  write "IMPHC.Install.Setup OK",!
halt
EOF
