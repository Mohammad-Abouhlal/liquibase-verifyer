# Liquibase-Verifyer mit Podman

Wie `../README.md`, aber **ohne Docker Desktop** – nur `podman`. Die Skripte brauchen kein Compose.
Die Test-DB (`lbv-oracle`) läuft auf Port **1522**; deine echte DB wird nicht angefasst.

## Voraussetzungen
- `podman` installiert (Windows/macOS: vorher `podman machine init` und `podman machine start`)
- Einmalig im Projektroot: `.\mvnw.cmd -q compile` (lädt die benötigten Jars nach `~/.m2`)
- Linux/WSL/Git-Bash: zusätzlich `unzip`

## Benutzung (im Ordner `liquibase-verifyer/podman`)

| Zweck | Windows (PowerShell) | Linux/macOS/WSL |
|---|---|---|
| **Alles prüfen** (frische DB, 2× update) | `.\verify.ps1` | `./verify.sh` |
| Nur neue Changesets auf bestehender Test-DB | `.\verify.ps1 update` | `./verify.sh update` |
| Container + Netzwerk löschen | `.\verify.ps1 reset` | `./verify.sh reset` |
| Container stoppen (Daten bleiben) | `.\verify.ps1 stop` | `./verify.sh stop` |

Der erste Lauf lädt die Images (Oracle ~1 GB) und braucht 1–3 Minuten.

## Unterschiede zur Docker-Variante
- Die Skripte nutzen `podman network`/`podman run` direkt (kein `podman-compose` nötig); die Compose-Datei ist optional.
- Voll qualifizierte Image-Namen (`docker.io/...`), damit Podman keine Registry-Abfrage stellt.
- Volume-Mounts mit `:z`, damit es auch unter SELinux (Fedora/RHEL) funktioniert.
- Das Warten auf Oracle läuft über `podman exec ... healthcheck.sh` statt über `--wait`.

## Hinweise
- Kontext: `.\verify.ps1 -Contexts prod` bzw. `LIQUIBASE_CONTEXTS=prod ./verify.sh` (Standard `demo`).
- Images überschreiben: `ORACLE_IMAGE`, `LIQUIBASE_IMAGE` (z. B. interne Registry hinter Proxy).
- In die Test-DB schauen: `podman exec -it lbv-oracle sqlplus LBTEST/LbTest2026@//localhost:1521/XEPDB1`
- Unter Git-Bash auf Windows besser `verify.ps1` benutzen (Pfade zu `podman.exe`).
- Rootless-Podman: Wenn Liquibase die gemounteten Dateien nicht lesen kann, die Dateien für „andere“ lesbar machen (`chmod -R o+r ../../src/main/resources work`).

## Anderes Projekt (z. B. `src/main/resources/liquibase/migrations`)
Die Skripte brauchen kein Compose. Sie mounten einen Resources-Ordner nach `/changelog`; der Changelog-Pfad
wird **relativ zu diesem Ordner** angegeben.

```powershell
.\verify.ps1 -Resources C:\Pfad\Project\src\main\resources -Changelog liquibase/migrations/changelog-master.yaml
```
```bash
RESOURCES_DIR=/pfad/Project/src/main/resources CHANGELOG_FILE=liquibase/migrations/changelog-master.yaml ./verify.sh
```

Hinweise: `changelog-master.yaml` durch deinen Master-Changelog ersetzen (nur SQL-Dateien ohne Master reichen nicht).
`include`/`sqlFile`-Pfade im Changelog müssen zum Ordner passen (z. B. `liquibase/migrations/001.sql` oder `includeAll`).
Das Spring-Batch-Schema wird nur benötigt, wenn dein Changelog es einbindet; sonst erscheint nur ein Hinweis.

## Alternative: mit Compose-Datei
`docker-compose.yml` in diesem Ordner läuft mit `podman compose` (oder `podman-compose`).
Die Jars in `work/` entstehen beim ersten Lauf von `verify.ps1`/`verify.sh` (oder `verify.* update`).

```powershell
podman compose up -d oracle          # DB starten, ggf. 1-3 Minuten warten (podman ps -> "healthy")
podman compose --profile tools run --rm liquibase `
  --search-path=/changelog,/extra --changelog-file=db/changelog/db.changelog-master.yaml `
  --url=jdbc:oracle:thin:@//oracle:1521/XEPDB1 --username=LBTEST --password=LbTest2026 `
  --contexts=demo update
podman compose down -v               # aufraeumen
```

Unterschied: Das Compose-Netzwerk nennt den Host `oracle` (Skripte: `lbv-oracle`). `up --wait` fehlt in
`podman-compose`, daher wartet man hier selbst auf `healthy`. Die Skripte erledigen das automatisch und sind der empfohlene Weg.

## Hinweise
