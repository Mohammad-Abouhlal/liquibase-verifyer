# Liquibase-Verifyer

Führt **alle** Liquibase-Migrationen (`src/main/resources/db/changelog`) gegen ein Wegwerf-Oracle in Docker aus.
So findest du SQL-/Syntaxfehler (z. B. `ORA-00933`), bevor du die echte Datenbank anfasst.
Die echte DB (`INSURANCE`, Port 1521) wird **nie** angefasst – die Test-DB läuft auf Port **1522**.

## Voraussetzungen
- Docker Desktop läuft
- Einmalig im Projektroot: `.\mvnw.cmd -q compile` (lädt die benötigten Jars nach `~/.m2`)

## Benutzung
Im Ordner `liquibase-verifyer` ausführen.

| Zweck | Windows (PowerShell) | Linux/macOS/Git-Bash |
|---|---|---|
| **Alles prüfen** (frische DB, 2× update) | `.\verify.ps1` | `./verify.sh` |
| Nur neue Changesets auf bestehender Test-DB | `.\verify.ps1 update` | `./verify.sh update` |
| Test-DB löschen | `.\verify.ps1 reset` | `./verify.sh reset` |
| Container stoppen (Daten bleiben) | `.\verify.ps1 stop` | `./verify.sh stop` |

Der erste Lauf lädt das Oracle-Image (~1 GB) und braucht 1–3 Minuten.

## Typischer Ablauf bei neuer Migration
1. SQL-Datei in `src/main/resources/db/changelog/` anlegen und in `db.changelog-master.yaml` eintragen.
2. `.\verify.ps1` ausführen.
3. Bei Fehler: Datei korrigieren, erneut `.\verify.ps1`. (Bei `verify` startet die DB jedes Mal frisch.)
4. Erst bei `OK` die Anwendung gegen die echte DB starten.

## Hinweise
- Lauf 2 beweist, dass nichts doppelt ausgeführt wird (Liquibase-Checksummen/`DATABASECHANGELOG`).
- Kontext standardmäßig `demo`; anderer Kontext: `.\verify.ps1 -Contexts prod` bzw. `LIQUIBASE_CONTEXTS=prod ./verify.sh`.
- Direkt in die Test-DB schauen: `docker exec -it liquibase-verifyer-oracle sqlplus LBTEST/LbTest2026@//localhost:1521/XEPDB1`
- Liquibase-Version anpassen: Umgebungsvariable `LIQUIBASE_IMAGE` (Standard `liquibase/liquibase:4.31.1`).
- Zugangsdaten gelten nur für diese lokale Wegwerf-DB; `work/` ist in `.gitignore`.

