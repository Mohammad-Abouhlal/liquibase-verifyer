# Anleitung: Liquibase-Migrationen mit Podman prüfen

Zwei Wege, beide führen die Migrationen gegen ein **Wegwerf-Oracle** aus (Port 1522, echte DB bleibt unberührt):

- **Teil A – ohne Compose:** alle `podman`-Befehle einzeln (oder fertig als Skript `verify.ps1` / `verify.sh`)
- **Teil B – mit Compose:** `podman compose` mit `docker-compose.yml`

Die Beispiele zeigen den Pfad deines anderen Projekts: Changelog `liquibase/master.xml`
unter `Project\src\main\resources`. Für dieses Projekt: Changelog `db/changelog/db.changelog-master.yaml`.

---

## 0. Voraussetzungen (einmalig)

1. Podman installiert. Windows/macOS zusätzlich:
   ```powershell
   podman machine init
   podman machine start
   ```
2. Oracle-JDBC-Treiber `ojdbc11.jar` vorhanden (liegt nach `mvnw compile` in `~/.m2`):
   `%USERPROFILE%\.m2\repository\com\oracle\database\jdbc\ojdbc11\<version>\ojdbc11-<version>.jar`
3. Nur falls dein Changelog das Spring-Batch-Schema einbindet: `spring-batch-core-<version>.jar` aus `~/.m2`.

---

## Teil A – ohne Compose

### A1. Der einfachste Weg: fertiges Skript

Im Ordner `liquibase-verifyer/podman`:

```powershell
# Windows
.\verify.ps1 -Resources C:\Pfad\Project\src\main\resources -Changelog liquibase/master.xml
```
```bash
# Linux / WSL
RESOURCES_DIR=/pfad/Project/src/main/resources CHANGELOG_FILE=liquibase/master.xml ./verify.sh
```

| Befehl | Wirkung |
|---|---|
| `verify` (Standard) | frische DB, `update` zweimal, `history` |
| `update` | nur neue Changesets auf bestehender Test-DB |
| `reset` | Container und Netzwerk löschen |
| `stop` | Container stoppen, Daten bleiben |

Beispiel: `.\verify.ps1 reset` bzw. `./verify.sh reset`.
Weitere Optionen: `-Contexts <name>` bzw. `LIQUIBASE_CONTEXTS=<name>` (Standard `demo`).

### A2. Alle Befehle einzeln (zum Verstehen oder wenn kein Skript erlaubt ist)

**Schritt 1 – Variablen setzen**

```powershell
# PowerShell
$RES  = "C:/Pfad/Project/src/main/resources"      # Resources-Ordner, Schrägstriche!
$CHG  = "liquibase/master.xml"                     # Changelog relativ zu $RES
$WORK = "C:/Pfad/liquibase-verifyer/podman/work"   # Arbeitsordner für Jars
```
```bash
# bash
RES=/pfad/Project/src/main/resources
CHG=liquibase/master.xml
WORK=$PWD/work
```

**Schritt 2 – Treiber bereitstellen**

```powershell
New-Item -ItemType Directory -Force "$WORK/lib","$WORK/extra" | Out-Null
Copy-Item "$HOME\.m2\repository\com\oracle\database\jdbc\ojdbc11\<version>\ojdbc11-<version>.jar" "$WORK/lib/ojdbc11.jar"
```
```bash
mkdir -p "$WORK/lib" "$WORK/extra"
cp ~/.m2/repository/com/oracle/database/jdbc/ojdbc11/<version>/ojdbc11-<version>.jar "$WORK/lib/ojdbc11.jar"
```

*Nur wenn der Changelog `org/springframework/batch/core/schema-oracle.sql` einbindet:*
```bash
unzip -o -q ~/.m2/repository/org/springframework/batch/spring-batch-core/<version>/spring-batch-core-<version>.jar \
  'org/springframework/batch/core/schema-oracle.sql' -d "$WORK/extra"
```
(Windows: Jar mit 7-Zip/Explorer öffnen und die Datei nach `work/extra/org/springframework/batch/core/` kopieren.)

**Schritt 3 – Netzwerk und Oracle starten**

```bash
podman network create lbv-net
podman run -d --name lbv-oracle --network lbv-net -p 1522:1521 \
  -e ORACLE_PASSWORD=verify -e APP_USER=LBTEST -e APP_USER_PASSWORD=LbTest2026 \
  docker.io/gvenzl/oracle-xe:21-slim-faststart
```
PowerShell: gleiche Befehle, Zeilenumbruch mit `` ` `` statt `\`.

**Schritt 4 – Warten, bis Oracle bereit ist (1–3 Minuten)**

```bash
podman exec lbv-oracle healthcheck.sh && echo bereit
```
Wiederholen, bis `bereit` erscheint (oder `podman logs lbv-oracle` → „DATABASE IS READY TO USE!“).

**Schritt 5 – Migration ausführen**

```bash
podman run --rm --network lbv-net \
  -v "$RES:/changelog:ro,z" \
  -v "$WORK/extra:/extra:ro,z" \
  -v "$WORK/lib/ojdbc11.jar:/liquibase/lib/ojdbc11.jar:ro,z" \
  docker.io/liquibase/liquibase:4.31.1 \
  --search-path=/changelog,/extra \
  --changelog-file="$CHG" \
  --url=jdbc:oracle:thin:@//lbv-oracle:1521/XEPDB1 \
  --username=LBTEST --password=LbTest2026 \
  --contexts=demo \
  update
```
PowerShell: Backticks statt `\`. Auf **Git-Bash (Windows)** vorher `export MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*'`, sonst werden `/changelog` und `/extra` zu Windows-Pfaden verfälscht.

Befehl **ein zweites Mal** ausführen: darf nichts mehr anwenden (Wiederholbarkeit). Mit `history` statt `update` siehst du alle ausgeführten Changesets.

**Schritt 6 – Aufräumen**

```bash
podman rm -f lbv-oracle
podman network rm lbv-net
```

### A3. Fehler lesen

- `ORA-00933` / `ORA-xxxxx`: SQL fehlerhaft – Datei korrigieren, Schritt 5 erneut. Für sauberen Neustart zuerst Schritt 6 und 3–4.
- `... does not exist`: Changelog-Pfad passt nicht zum Resources-Ordner (Pfad **relativ** zu `$RES`, mit `/`).
- Mit `endDelimiter: "\n/"` braucht jedes Statement eine eigene `/`-Zeile (kein `;`, außer in PL/SQL-Blöcken).

---

## Teil B – mit Compose

Datei: `docker-compose.yml` in diesem Ordner (läuft mit `podman compose` oder `podman-compose`).
Mounts verweisen auf `../../src/main/resources` (**dieses** Projekt). Für ein anderes Projekt die Zeile
`- ../../src/main/resources:/changelog:ro,z` auf deinen Resources-Ordner ändern, z. B.
`- C:/Pfad/Project/src/main/resources:/changelog:ro,z`.

1. Schritt 2 aus Teil A ausführen (Jars nach `work/lib` bzw. `work/extra`).
2. Datenbank starten und warten:
   ```powershell
   podman compose up -d oracle
   podman ps          # warten, bis STATUS "healthy" zeigt
   ```
3. Migration ausführen (Host heißt hier `oracle`):
   ```powershell
   podman compose --profile tools run --rm liquibase `
     --search-path=/changelog,/extra --changelog-file=liquibase/master.xml `
     --url=jdbc:oracle:thin:@//oracle:1521/XEPDB1 --username=LBTEST --password=LbTest2026 `
     --contexts=demo update
   ```
   Zweiten Lauf zur Kontrolle wiederholen; `history` statt `update` zeigt die Changesets.
4. Aufräumen:
   ```powershell
   podman compose down -v
   ```

`podman-compose` kennt kein `up --wait` – deshalb Schritt 2 manuell abwarten.

---

## Kurzüberblick

| | Teil A (Skript) | Teil A (einzeln) | Teil B (Compose) |
|---|---|---|---|
| Aufwand | gering | mittel | mittel |
| Compose nötig | nein | nein | ja |
| Wartet auf DB automatisch | ja | nein | nein |
| Anderes Projekt | Parameter | Variablen `$RES`/`$CHG` | Mount in Datei ändern |

Zugangsdaten gelten nur für diese lokale Wegwerf-DB (nie für echte Umgebungen verwenden).

