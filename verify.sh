#!/usr/bin/env bash
# Fuehrt die Liquibase-Migrationen gegen ein Wegwerf-Oracle (Docker) aus.
# Aufruf: ./verify.sh [verify|update|reset|stop]
set -euo pipefail
cd "$(dirname "$0")"

# Git-Bash/MSYS (Windows) wandelt Argumente wie /changelog sonst in C:/Program Files/Git/changelog um.
export MSYS_NO_PATHCONV=1
export MSYS2_ARG_CONV_EXCL='*'

CMD="${1:-verify}"
CONTEXTS="${LIQUIBASE_CONTEXTS:-demo}"
COMPOSE=(docker compose -f docker-compose.yml)
M2="${HOME}/.m2/repository"

LB_ARGS=(
  --search-path=/changelog,/extra
  --changelog-file=db/changelog/db.changelog-master.yaml
  --url=jdbc:oracle:thin:@//oracle:1521/XEPDB1
  --username=LBTEST
  --password=LbTest2026
  --contexts="${CONTEXTS}"
)

lb() { "${COMPOSE[@]}" --profile tools run --rm liquibase "${LB_ARGS[@]}" "$@"; }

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
    [ -n "$jar" ] || { echo "spring-batch-core.jar nicht in ~/.m2 gefunden. Zuerst im Projektroot: ./mvnw -q compile"; exit 1; }
    unzip -o -q "$jar" 'org/springframework/batch/core/schema-oracle.sql' -d work/extra
  fi
}

start_db() { "${COMPOSE[@]}" up -d --wait oracle; }
reset_db() { "${COMPOSE[@]}" down -v --remove-orphans; }

case "$CMD" in
  verify)   # frische DB, 2x update (Wiederholbarkeit), Historie anzeigen
    prepare; reset_db; start_db
    echo "== Lauf 1: update auf leerem Schema =="; lb update
    echo "== Lauf 2: update erneut (darf nichts mehr ausfuehren) =="; lb update
    echo "== Ausgefuehrte Changesets =="; lb history
    echo "OK: alle Migrationen syntaktisch und logisch ausfuehrbar."
    ;;
  update)   # nur neue Changesets auf bestehender Verifyer-DB (inkrementell testen)
    prepare; start_db; lb update
    ;;
  reset)    # DB loeschen
    reset_db
    ;;
  stop)     # Container stoppen, Daten behalten
    "${COMPOSE[@]}" stop
    ;;
  *) echo "Aufruf: $0 [verify|update|reset|stop]"; exit 2 ;;
esac

