#!/usr/bin/env bash
# Fuehrt Liquibase OHNE Docker/Podman aus, mit den Jars aus ~/.m2 (Maven-Projekt, das Liquibase bereits nutzt).
# Beispiel:
#   ./run-liquibase.sh /pfad/Project liquibase/master.xml "jdbc:oracle:thin:@//localhost:1521/XEPDB1" LBTEST [update]
# Passwort: Umgebungsvariable LB_PASSWORD oder Abfrage.
set -euo pipefail

PROJECT="${1:?Projektordner (mit pom.xml)}"
CHANGELOG="${2:?Changelog relativ zu SearchPath, z.B. liquibase/master.xml}"
URL="${3:?JDBC-URL}"
USER="${4:?Benutzer}"
COMMAND="${5:-update}"
SEARCH="${SEARCH_PATH:-$PROJECT/src/main/resources}"
CONTEXTS="${LIQUIBASE_CONTEXTS:-}"

[ -f "$PROJECT/pom.xml" ] || { echo "Keine pom.xml in $PROJECT"; exit 1; }
[ -d "$SEARCH" ] || { echo "SearchPath nicht gefunden: $SEARCH"; exit 1; }
if [ -z "${LB_PASSWORD:-}" ]; then read -r -s -p "Passwort fuer $USER: " LB_PASSWORD; echo; fi

cd "$PROJECT"
MVN=mvn; [ -x ./mvnw ] && MVN=./mvnw
mkdir -p target
echo "Ermittle Classpath offline aus ~/.m2 ..."
"$MVN" -o -q dependency:build-classpath -Dmdep.outputFile=target/lb-classpath.txt -Dmdep.includeScope=runtime \
  || { echo "Classpath offline nicht ermittelbar (maven-dependency-plugin fehlt evtl. in ~/.m2)."; exit 1; }

ARGS=(--search-path="$SEARCH" --changelog-file="$CHANGELOG" --url="$URL" --username="$USER" --password="$LB_PASSWORD")
[ -n "$CONTEXTS" ] && ARGS+=(--contexts="$CONTEXTS")

exec java -cp "$(cat target/lb-classpath.txt)" liquibase.integration.commandline.LiquibaseCommandLine "${ARGS[@]}" "$COMMAND"

