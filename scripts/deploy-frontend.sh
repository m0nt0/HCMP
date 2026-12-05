#!/usr/bin/env bash
# Build the frontend and load it INTO IRIS as the generated class %ZHCMP.Web.Assets; %ZHCMP.REST.Static serves it from the /hcmp web application. No files are
# copied into the csp directory. Run scripts/load.sh first (it loads %ZHCMP.REST.Static/%ZHCMP.Install).
set -euo pipefail
# Git Bash: do not rewrite the container paths (/tmp/...) passed to docker into Windows paths
export MSYS_NO_PATHCONV=1

CONTAINER="${HCMP_CONTAINER:-hcmp-discovery}"
# pwd -W: on Windows (Git Bash) a C:/... path that docker.exe and python understand too
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && (pwd -W 2>/dev/null || pwd))"
# the first Python 3 that runs: on Windows python3/python may be Microsoft Store stubs that only print a hint, py is the launcher
PY=""; for p in python3 python py; do "$p" -c 'import sys; sys.exit(sys.version_info[0] != 3)' >/dev/null 2>&1 && { PY="$p"; break; }; done
[ -n "$PY" ] || { echo "Python 3 not found" >&2; exit 1; }
OUT="$(cd "$(mktemp -d)" && (pwd -W 2>/dev/null || pwd))/HCMP.Web.Assets.cls"

echo "Building frontend..."
(cd "$REPO_ROOT/frontend" && npm run build)
"$PY" "$REPO_ROOT/scripts/gen-assets.py" "$REPO_ROOT/frontend/dist" "$OUT"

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
