#!/usr/bin/env bash
# Podman-Variante: fuehrt die Liquibase-Migrationen gegen ein Wegwerf-Oracle aus (ohne Docker/compose).
# Aufruf: ./verify.sh [verify|update|reset|stop]
set -euo pipefail
cd "$(dirname "$0")"

# Git-Bash/MSYS (Windows) wandelt Argumente wie /changelog sonst in Windows-Pfade um.
export MSYS_NO_PATHCONV=1
export MSYS2_ARG_CONV_EXCL='*'

CMD="${1:-verify}"
CONTEXTS="${LIQUIBASE_CONTEXTS:-demo}"
NAME=lbv-oracle
NET=lbv-net
ORACLE_IMAGE="${ORACLE_IMAGE:-docker.io/gvenzl/oracle-xe:21-slim-faststart}"
LB_IMAGE="${LIQUIBASE_IMAGE:-docker.io/liquibase/liquibase:4.31.1}"
ROOT="$(cd ../.. && pwd)"
HERE="$(pwd)"
M2="${HOME}/.m2/repository"

LB_ARGS=(
  --search-path=/changelog,/extra
  --changelog-file=db/changelog/db.changelog-master.yaml
  --url="jdbc:oracle:thin:@//${NAME}:1521/XEPDB1"
  --username=LBTEST
  --password=LbTest2026
  --contexts="${CONTEXTS}"
)

lb() {
  podman run --rm --network "$NET" \
    -v "$ROOT/src/main/resources:/changelog:ro,z" \
    -v "$HERE/work/extra:/extra:ro,z" \
    -v "$HERE/work/lib/ojdbc11.jar:/liquibase/lib/ojdbc11.jar:ro,z" \
    "$LB_IMAGE" "${LB_ARGS[@]}" "$@"
}

prepare() {
  mkdir -p work/lib work/extra
  if [ ! -f work/lib/ojdbc11.jar ]; then
    jar=$(find "$M2/com/oracle/database/jdbc/ojdbc11" -name 'ojdbc11-*.jar' 2>/dev/null | sort -V | tail -1 || true)
    if [ -n "$jar" ]; then
      cp "$jar" work/lib/ojdbc11.jar
    else
      echo "ojdbc11.jar nicht in ~/.m2 - lade von Maven Central ..."
      curl -fsSL -o work/lib/ojdbc11.jar \
        "https://repo1.maven.org/maven2/com/oracle/database/jdbc/ojdbc11/23.5.0.24.07/ojdbc11-23.5.0.24.07.jar"
    fi
  fi
  if [ ! -f work/extra/org/springframework/batch/core/schema-oracle.sql ]; then
    jar=$(find "$M2/org/springframework/batch/spring-batch-core" -name 'spring-batch-core-*.jar' 2>/dev/null | sort -V | tail -1 || true)
    if [ -n "$jar" ]; then
      unzip -o -q "$jar" 'org/springframework/batch/core/schema-oracle.sql' -d work/extra
    else
      echo "Hinweis: spring-batch-core.jar nicht gefunden - nur noetig, wenn der Changelog das Spring-Batch-Schema einbindet."
    fi
  fi
}

reset_db() {
  podman rm -f "$NAME" >/dev/null 2>&1 || true
  podman network rm -f "$NET" >/dev/null 2>&1 || true
}

start_db() {
  podman network exists "$NET" || podman network create "$NET" >/dev/null
  if podman container exists "$NAME"; then
    podman start "$NAME" >/dev/null
  else
    podman run -d --name "$NAME" --network "$NET" -p 1522:1521 \
      -e ORACLE_PASSWORD=verify -e APP_USER=LBTEST -e APP_USER_PASSWORD=LbTest2026 \
      "$ORACLE_IMAGE" >/dev/null
  fi
  echo "Warte auf Oracle (erster Start 1-3 Minuten) ..."
  for _ in $(seq 1 72); do
    if podman exec "$NAME" healthcheck.sh >/dev/null 2>&1; then echo "Oracle ist bereit."; return 0; fi
    sleep 5
  done
  echo "Timeout beim Warten auf Oracle. Letzte Logzeilen:"; podman logs --tail 50 "$NAME"; exit 1
}

case "$CMD" in
  verify)   # frische DB, 2x update (Wiederholbarkeit), Historie anzeigen
    prepare; reset_db; start_db
    echo "== Lauf 1: update auf leerem Schema =="; lb update
    echo "== Lauf 2: update erneut (darf nichts mehr ausfuehren) =="; lb update
    echo "== Ausgefuehrte Changesets =="; lb history
    echo "OK: alle Migrationen syntaktisch und logisch ausfuehrbar."
    ;;
  update)   # nur neue Changesets auf bestehender Verifyer-DB
    prepare; start_db; lb update
    ;;
  reset)    # Container + Netzwerk loeschen
    reset_db
    ;;
  stop)     # Container stoppen, Daten behalten
    podman stop "$NAME"
    ;;
  *) echo "Aufruf: $0 [verify|update|reset|stop]"; exit 2 ;;
esac

