#!/usr/bin/env bash
# Loads the Interoperability test fixture (tests/fixtures/HCMPDemo) into an instance: interop-enabled namespace HCMPDEMO
# (own database) with a tiny production HCMPDemo.Production. NOT part of the HCMP package.
# Usage: HCMP_CONTAINER=hcmp-interop bash tests/fixtures/load-interop-demo.sh
set -euo pipefail
CONTAINER="${HCMP_CONTAINER:-hcmp-discovery}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
docker exec -u root "$CONTAINER" rm -rf /tmp/hcmpdemo-src
docker cp "$HERE/HCMPDemo" "$CONTAINER:/tmp/hcmpdemo-src"
docker exec -u root "$CONTAINER" chown -R irisowner:irisowner /tmp/hcmpdemo-src
docker exec -i "$CONTAINER" iris session iris -U %SYS < "$HERE/setup.script"
