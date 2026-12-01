#!/usr/bin/env bash
# Copies the web build into the test stack's browser container, runs a tour script and fetches the screenshots.
#   tool/preview.sh [--seed] [tour arguments]      e.g. tool/preview.sh --seed --dark
#   SCRIPT=other.mjs tool/preview.sh               run another script from tool/
# Before: flutter build web --release --base-href /app/ --no-web-resources-cdn
#         docker compose -f tool/dev-compose.yml up -d --wait     (see dev-compose.yml)
# The browser container is recreated on every run (files copied in with docker cp cannot be replaced from inside).
set -euo pipefail
cd "$(dirname "$0")/.."
C=sisdev-pw-1
OUT=${SHOTS_DIR:-build/shots}
TGZ=${PLAYWRIGHT_TGZ:?path of the playwright-core tarball (npm pack playwright-core@1.58.2)}

docker compose -f tool/dev-compose.yml up -d --force-recreate --no-deps pw >/dev/null 2>&1
docker cp -q build/web "$C":/home/pwuser/web
for f in tool/*.mjs; do docker cp -q "$f" "$C":/home/pwuser/; done
docker cp -q "$TGZ" "$C":/tmp/pw.tgz
docker exec "$C" sh -c 'mkdir -p node_modules/playwright-core && tar -xzf /tmp/pw.tgz -C node_modules/playwright-core --strip-components=1'
if [ "${1:-}" = "--seed" ]; then shift; fi
# Seeding is idempotent (skips when the demo course exists); its output tells the tour which ids to open.
docker exec "$C" sh -c 'node seed.mjs > seed.json && cat seed.json'
docker exec -d "$C" sh -c 'node serve.mjs ./web 8080 >serve.log 2>&1'
sleep 2
docker exec "$C" node "${SCRIPT:-shots.mjs}" "$@"
mkdir -p "$OUT"
docker cp -q "$C":/home/pwuser/shots/. "$OUT"/
ls "$OUT" | wc -l
