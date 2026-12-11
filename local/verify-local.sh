#!/usr/bin/env bash
# Startet Oracle-Slim (Docker ODER Podman) und fuehrt Liquibase LOKAL (Jars aus ~/.m2) dagegen aus.
# Aufruf: ./verify-local.sh /pfad/Project liquibase/master.xml [--reset] [--keep]
set -euo pipefail
cd "$(dirname "$0")"

PROJECT="${1:?Projektordner (mit pom.xml)}"
CHANGELOG="${2:?Changelog relativ zu src/main/resources, z.B. liquibase/master.xml}"
shift 2
RESET=0; KEEP=0
for a in "$@"; do case "$a" in --reset) RESET=1;; --keep) KEEP=1;; esac; done

if command -v podman >/dev/null 2>&1; then ENGINE=podman
elif command -v docker >/dev/null 2>&1; then ENGINE=docker
else echo "Weder podman noch docker gefunden."; exit 1; fi
echo "Container-Engine: $ENGINE"

NAME=lbv-oracle-local; PORT=1522; USER=LBTEST; PASS=LbTest2026
IMAGE="${ORACLE_IMAGE:-docker.io/gvenzl/oracle-xe:21-slim-faststart}"
URL="jdbc:oracle:thin:@//localhost:${PORT}/XEPDB1"

[ "$RESET" = 1 ] && "$ENGINE" rm -f "$NAME" >/dev/null 2>&1 || true

if "$ENGINE" container inspect "$NAME" >/dev/null 2>&1; then
  "$ENGINE" start "$NAME" >/dev/null
else
  "$ENGINE" run -d --name "$NAME" -p "${PORT}:1521" \
    -e ORACLE_PASSWORD=verify -e APP_USER="$USER" -e APP_USER_PASSWORD="$PASS" "$IMAGE" >/dev/null
fi

echo "Warte auf Oracle (erster Start 1-3 Minuten) ..."
ready=0
for _ in $(seq 1 72); do
  if "$ENGINE" exec "$NAME" healthcheck.sh >/dev/null 2>&1; then ready=1; break; fi
  sleep 5
done
[ "$ready" = 1 ] || { "$ENGINE" logs --tail 50 "$NAME"; echo "Timeout."; exit 1; }
echo "Oracle ist bereit: $URL"

export LB_PASSWORD="$PASS"
cleanup() { [ "$KEEP" = 1 ] || { "$ENGINE" rm -f "$NAME" >/dev/null 2>&1 || true; echo "Container entfernt."; }; }
trap cleanup EXIT

echo "== Lauf 1: update ==";                        ./run-liquibase.sh "$PROJECT" "$CHANGELOG" "$URL" "$USER" update
echo "== Lauf 2: update (darf nichts mehr tun) =="; ./run-liquibase.sh "$PROJECT" "$CHANGELOG" "$URL" "$USER" update
echo "== history ==";                               ./run-liquibase.sh "$PROJECT" "$CHANGELOG" "$URL" "$USER" history
echo "OK: Migrationen fehlerfrei ausgefuehrt."

