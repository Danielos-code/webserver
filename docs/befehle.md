# Befehlsreferenz

Alle Befehle, die in diesem Projekt tatsächlich verwendet wurden, mit kurzer
Erklärung. Wächst mit jeder Etappe mit.

> Nichts davon muss auswendig gewusst werden. Wichtig ist zu wissen, *dass* es
> für ein Problem einen Befehl gibt. Jede Docker-Unterebene erklärt sich selbst:
> `docker volume --help`, `docker run --help`.

---

## Docker — System und Diagnose

| Befehl | Zweck |
|---|---|
| `docker --version` | Version der CLI |
| `docker compose version` | Version des Compose-Plugins |
| `systemctl is-active docker` | Läuft der Daemon? |
| `systemctl show docker --property=Environment` | Welche Umgebung kennt der Daemon? (Proxy!) |
| `sudo systemctl daemon-reload` | systemd neu einlesen nach Änderung an einer Unit |
| `sudo systemctl restart docker` | Daemon mit neuer Umgebung neu starten |

Die CLI (`docker`) führt nichts selbst aus, sie spricht über den Socket
`/var/run/docker.sock` mit dem Daemon (`dockerd`), der als root läuft.

## Images

| Befehl | Zweck |
|---|---|
| `docker images` | Lokal vorhandene Images |
| `docker pull <image>` | Image holen, ohne es zu starten |
| `docker image history <image>` | Aus welchen Schichten besteht das Image? |
| `docker image prune` | Ungenutzte Images aufräumen |

Ein Imagename wird still vervollständigt:
`nginx` → `docker.io/library/nginx:latest`
(Registry / Namensraum / Tag).

## Container — Lebenszyklus

| Befehl | Zweck |
|---|---|
| `docker run <image>` | **Neuen** Container erzeugen und starten (pull + create + start) |
| `docker start <name>` | **Vorhandenen** Container wieder starten |
| `docker stop <name>` | Container stoppen |
| `docker ps` | Laufende Container |
| `docker ps -a` | Alle Container, auch gestoppte |
| `docker ps -aq` | Nur die IDs (`-q` = quiet), praktisch für `$(...)` |
| `docker rm <name>` | Gestoppten Container löschen |
| `docker rm -f <name>` | Container löschen, auch wenn er läuft |
| `docker rm -f $(docker ps -aq)` | Alle Container löschen |
| `docker container prune` | Alle gestoppten Container löschen |

`docker run` erzeugt **immer** einen neuen Container. Mehrfaches Ausführen
ergibt mehrere Container aus demselben Image.

Status `Exited (0)` = sauber beendet, alles andere ist ein Fehlercode.

## Container — wichtige Optionen bei `run`

| Option | Bedeutung |
|---|---|
| `-d` | detached — läuft im Hintergrund, Terminal bleibt frei |
| `--name <name>` | Eigener Name statt zufälligem `peaceful_feistel` |
| `--rm` | Container löscht sich beim Stoppen selbst (gut für Experimente) |
| `-p 8080:80` | Portweiterleitung `<host>:<container>` |
| `-e KEY=wert` | Umgebungsvariable im Container setzen |
| `-v name:/pfad` | Volume einhängen `<volume>:<pfad im container>` |
| `-it` | Interaktiv mit Terminal (für Shells) |

`EXPOSE` im Image ist **nur Dokumentation** und öffnet nichts. Erst `-p` baut
die Brücke vom Host in den Container.

## Container — hineinschauen

| Befehl | Zweck |
|---|---|
| `docker logs <name>` | Alles, was der Container nach stdout geschrieben hat |
| `docker logs -f <name>` | Laufend mitlesen |
| `docker exec -it <name> bash` | Interaktive Shell **im laufenden** Container |
| `docker exec <name> printenv` | Umgebungsvariablen im Container |
| `docker inspect <name>` | Vollständige Konfiguration als JSON |
| `docker inspect <name> --format '{{json .Config.Volumes}}'` | Gezielt ein Feld auslesen |

`docker logs` ist das **erste** Werkzeug, wenn ein Container sofort wieder
stirbt.

## Volumes

| Befehl | Zweck |
|---|---|
| `docker volume ls` | Alle Volumes (lange Hex-Namen = anonym) |
| `docker volume create <name>` | Named Volume anlegen |
| `docker volume inspect <name>` | Details, u.a. `Mountpoint` auf dem Host |
| `docker volume prune -f` | Verwaiste Volumes löschen |

`docker rm` löscht Container, **nicht** deren Volumes. Anonyme Volumes bleiben
sonst dauerhaft auf der Platte liegen.

- **Named Volume** (`-v name:/pfad`) — Docker verwaltet den Ort, portabel.
  Für Daten, die die Anwendung selbst verwaltet.
- **Bind Mount** (`-v /host/pfad:/pfad`) — eigener Ordner, maschinenspezifisch.
  Für Konfiguration, die im Editor bearbeitet und versioniert wird.

## Docker Compose

Beschreibt den kompletten Stack in `docker-compose.yml`. Alle Befehle werden im
Verzeichnis ausgefuehrt, in dem diese Datei liegt.

| Befehl | Zweck |
|---|---|
| `docker compose up -d` | Alles starten (im Hintergrund) |
| `docker compose down` | Alles stoppen und Container loeschen — **Volumes bleiben** |
| `docker compose down -v` | Dasselbe, **plus alle Volumes des Projekts** — Daten weg |
| `docker compose ps` | Status der Services |
| `docker compose logs <service>` | Logs eines Services |
| `docker compose logs -f` | Alle Logs laufend mitlesen |
| `docker compose restart <service>` | Einzelnen Service neu starten |
| `docker compose config` | Datei mit aufgeloesten Variablen anzeigen |
| `docker compose pull` | Neuere Images holen |

Compose benennt alles nach dem Projekt, und das ist der Ordnername:
`webserver_default` (Netzwerk), `webserver-db-1` (Container).
Im Netzwerk heissen die Container aber nach ihrem Service — also `db` und `wiki`.

Ein eigener `networks:`-Abschnitt ist nicht noetig: Compose legt fuer das
Projekt automatisch ein Netzwerk an.

Variablen kommen aus der Datei `.env` im selben Verzeichnis, die Compose von
selbst einliest:

```yaml
POSTGRES_PASSWORD: ${DB_PASSWORD:?DB_PASSWORD fehlt}
```

`:?` bedeutet: fehlt die Variable, abbrechen und diesen Text anzeigen.

## Nginx

| Befehl | Zweck |
|---|---|
| `docker compose exec nginx nginx -t` | Konfiguration auf Fehler pruefen |
| `docker compose exec nginx nginx -s reload` | Konfiguration neu einlesen, ohne Unterbrechung |
| `docker compose restart nginx` | Container komplett neu starten |
| `docker compose logs nginx` | Zugriffe und Fehler ansehen |

Eine geaenderte Konfigurationsdatei wirkt **nicht** von selbst. Erst `-t`
pruefen, dann `-s reload`.

Die wichtigste Zeile der Konfiguration:

```nginx
proxy_pass http://wiki:3000;
```

Gib die Anfrage weiter an den Container namens `wiki`, Port 3000. Der Name
funktioniert, weil beide im selben Compose-Netzwerk liegen.

## HTTP-Statuscodes beim Debuggen

| Code | Wer antwortet | Bedeutung |
|---|---|---|
| **502** Bad Gateway | der Proxy | Hintermann nicht erreichbar oder antwortet Unsinn |
| **504** Gateway Timeout | der Proxy | Hintermann da, aber zu langsam |
| **413** Payload Too Large | der Proxy | Upload groesser als `client_max_body_size` |
| **404** Not Found | die Anwendung | laeuft, aber diese Seite gibt es nicht |
| **500** Internal Server Error | die Anwendung | laeuft, ist aber gestolpert |

Faustregel: **5xx vom Proxy heisst Infrastrukturproblem, 4xx und 500 heissen
Anwendungsproblem.** Das grenzt die Suche sofort ein.

## Caching in Nginx

| Befehl | Zweck |
|---|---|
| `curl -sk -I https://localhost/_assets/js/app.js \| grep -i x-cache` | Kam die Antwort aus dem Speicher? |
| `docker compose exec nginx du -sh /var/cache/nginx/wiki` | Wie gross ist der Speicher? |
| `docker compose exec nginx find /var/cache/nginx/wiki -type f \| wc -l` | Wie viele Eintraege? |
| `docker compose exec nginx rm -rf /var/cache/nginx/wiki/*` | Speicher leeren |

Werte von `X-Cache-Status`:

| Wert | Bedeutung |
|---|---|
| `MISS` | war nicht im Speicher, wurde beim Hintermann geholt |
| `HIT` | kam aus dem Speicher |
| `EXPIRED` | war da, aber zu alt — neu geholt |
| `BYPASS` | absichtlich uebergangen |
| `STALE` | veralteter Eintrag, weil der Hintermann nicht erreichbar war |

Was die Anwendung selbst erlaubt, steht in ihren Antwortkopfzeilen:

```bash
curl -sk -I https://localhost/_assets/js/app.js | grep -i cache-control
# cache-control: public, max-age=604800   -> darf 7 Tage gespeichert werden
```

Fehlt `cache-control`, ist das eine Ansage: nicht zwischenspeichern.

**Regel:** Nur zwischenspeichern, was fuer alle Besucher gleich ist und sich
selten aendert. Seiten, die fuer angemeldete Benutzer anders aussehen, gehoeren
nie in einen Proxy-Cache — er kennt nur die Adresse, nicht den Betrachter.

## Netzwerke

| Befehl | Zweck |
|---|---|
| `docker network ls` | Alle Netzwerke auflisten |
| `docker network create <name>` | Eigenes Netzwerk anlegen |
| `docker network connect <netz> <container>` | Container in ein Netzwerk hängen |
| `docker network disconnect <netz> <container>` | Container aus einem Netzwerk nehmen |
| `docker network inspect <netz>` | Wer haengt drin, mit welcher IP? |
| `docker run --network <netz> ...` | Container gleich im richtigen Netzwerk starten |

Im **Standardnetzwerk** `bridge` werden Containernamen **nicht** aufgelöst.
In **selbst angelegten** Netzwerken schon — dort betreibt Docker einen
eingebauten DNS-Server. Deshalb funktioniert `DB_HOST=db`.

Namen pruefen, von einem Wegwerf-Container aus:

```bash
docker run --rm --network wiki-net alpine getent hosts db
```

`localhost` bedeutet in einem Container immer „dieser Container" — nie der
Host und nie ein anderer Container.

## PostgreSQL

| Befehl | Zweck |
|---|---|
| `docker exec -it db psql -U postgres` | Interaktiv in die Datenbank |
| `docker exec -it db psql -U postgres -c "SELECT 1;"` | Einzelne Anweisung ausführen und beenden |
| `docker exec db printenv PGDATA` | Wohin schreibt PostgreSQL seine Daten? |

Pflicht beim Start: `-e POSTGRES_PASSWORD=...`
Optional: `POSTGRES_USER`, `POSTGRES_DB`

### Innerhalb von psql

| Eingabe | Zweck |
|---|---|
| `\l` | Datenbanken auflisten |
| `\dt` | Tabellen auflisten |
| `\d <tabelle>` | Aufbau einer Tabelle |
| `\conninfo` | Mit wem bin ich verbunden? |
| `\q` | Beenden |
| `Strg+C` | Angefangene Eingabe abbrechen |

Der Prompt verrät den Zustand:

| Prompt | Bedeutung |
|---|---|
| `postgres=#` | bereit für eine neue Anweisung |
| `postgres-#` | Anweisung offen — es fehlt ein `;` |
| `postgres'#` | offenes Anführungszeichen |
| `postgres(#` | offene Klammer |

### SQL-Grundgerüst

```sql
CREATE TABLE notizen (
    id       SERIAL PRIMARY KEY,   -- zählt automatisch hoch, identifiziert eindeutig
    inhalt   TEXT NOT NULL,        -- darf nicht leer sein
    angelegt TIMESTAMP DEFAULT now()  -- wird automatisch gesetzt
);

INSERT INTO notizen (inhalt) VALUES ('Text');
SELECT * FROM notizen;
```

Das Semikolon beendet die Anweisung — ohne es wird nicht ausgeführt.

## TLS und Zertifikate

| Befehl | Zweck |
|---|---|
| `./scripts/zertifikat-erstellen.sh` | Selbst ausgestelltes Zertifikat erzeugen |
| `openssl x509 -in datei.crt -noout -subject -issuer -dates` | Zertifikat ansehen |
| `openssl x509 -in datei.crt -noout -ext subjectAltName` | Fuer welche Namen gilt es? |
| `echo \| openssl s_client -connect localhost:443 -servername localhost` | Was liefert der Server aus? |
| `curl -k https://localhost` | Verbinden **ohne** den Ausweis zu pruefen |
| `curl https://localhost` | Verbinden **mit** Pruefung |

Der Vergleich der letzten beiden Zeilen trennt die zwei Aufgaben von HTTPS:
Mit `-k` gelingt die Verbindung, ohne `-k` nicht. Verschluesselt ist sie in
beiden Faellen gleich stark — nur der Ausweis ist nicht nachpruefbar.

Ein Zertifikat ist **selbst ausgestellt**, wenn `subject` und `issuer`
identisch sind.

## Backup und Restore

### Skripte dieses Projekts

| Befehl | Zweck |
|---|---|
| `./scripts/backup.sh` | Dump erzeugen, pruefen, alte Sicherungen aufraeumen |
| `./scripts/restore.sh` | Vorhandene Sicherungen auflisten |
| `./scripts/restore.sh <datei>` | Sicherung zurueckspielen (fragt nach) |

### Von Hand

| Befehl | Zweck |
|---|---|
| `docker compose exec -T db pg_dump -U postgres wiki > datei.sql` | Dump erzeugen |
| `docker compose exec -T db psql -U postgres wiki < datei.sql` | Dump einspielen |
| `docker compose exec -T db psql -U postgres -c "DROP DATABASE wiki;"` | Datenbank loeschen |
| `docker compose exec -T db psql -U postgres -c "CREATE DATABASE wiki;"` | Datenbank anlegen |

Das `-T` ist nicht optional: ohne haengt Docker ein Terminal an, das
Zeilenenden veraendert. Die Datei sieht dann richtig aus, laesst sich aber
nicht sauber einspielen.

Vor `DROP DATABASE` muss `wiki` gestoppt werden — PostgreSQL loescht keine
Datenbank, mit der noch jemand verbunden ist:

```bash
docker compose stop wiki
```

Ein Dump ist **kein Abbild der Dateien**, sondern eine Bauanleitung aus
SQL-Anweisungen. Das Volume-Verzeichnis zu kopieren ist **kein** taugliches
Backup, solange die Datenbank laeuft.

## Windows mit WSL2

| Befehl | Wo | Zweck |
|---|---|---|
| `wsl --install` | PowerShell (Admin) | WSL2 einrichten, danach Neustart |
| `wsl --status` | PowerShell | Ist WSL2 aktiv? |
| `wsl -l -v` | PowerShell | Welche Distributionen gibt es? |
| `wsl` | PowerShell | In die Linux-Shell wechseln |

Docker Desktop muss den `docker`-Befehl ausdruecklich in die Distribution
hineinreichen: *Settings -> Resources -> WSL Integration* einschalten, dann
**die WSL-Shell neu oeffnen** — eine laufende Shell hat ihren PATH beim Start
bekommen.

**Das Repository gehoert ins Linux-Dateisystem:**

```bash
cd ~/Projekte          # richtig
cd /mnt/c/Users/...    # falsch: langsam, Rechteprobleme
```

### Bekannte Stolpersteine in WSL

| Symptom | Ursache | Lösung |
|---|---|---|
| `bad interpreter: /bin/bash^M` | Datei hat CRLF statt LF | `.gitattributes` mit `*.sh text eol=lf` |
| `sudo apt update`: `Network is unreachable` bei IPv6-Adressen | `sudo` raeumt die geerbten Proxy-Variablen weg | Proxy in `/etc/apt/apt.conf.d/95proxies` eintragen |
| `docker` nicht gefunden | WSL-Integration aus | Docker Desktop -> Resources -> WSL Integration |

Die Umgebung pruefen:

```bash
env | grep -i proxy          # was die Shell kennt
sudo env | grep -i proxy     # was sudo davon durchlaesst (meist nichts)
```

## PostgreSQL-Fehlercodes

| Code | Bedeutung |
|---|---|
| `3D000` | `invalid_catalog_name` — die Datenbank existiert nicht |
| `28P01` | Passwort falsch |
| `ECONNREFUSED` | kein PostgreSQL-Code: der Server ist gar nicht erreichbar |

Der Code grenzt die Suche sofort ein, auch wenn die Meldung selbst nichts
hergibt.

## systemd

| Befehl | Zweck |
|---|---|
| `systemctl is-active <dienst>` | Laeuft der Dienst? |
| `systemctl status <dienst>` | Zustand und letzte Logzeilen |
| `sudo systemctl daemon-reload` | Unit-Dateien neu einlesen (nach jeder Aenderung) |
| `sudo systemctl enable --now <timer>` | Beim Systemstart aktivieren und sofort starten |
| `sudo systemctl start <dienst>` | Von Hand ausloesen |
| `systemctl list-timers <timer>` | Wann laeuft der Timer das naechste Mal? |
| `journalctl -u <dienst> -n 20 --no-pager` | Logbuch eines Dienstes |
| `journalctl -u <dienst> -f` | Laufend mitlesen |

systemd ist das Programm, das beim Hochfahren alles andere startet — auch den
Docker-Daemon. `systemctl` ist der Befehl, um mit ihm zu sprechen.

Die Aufteilung bei geplanten Aufgaben:

| Datei | Bedeutung |
|---|---|
| `<name>.service` | **was** getan wird |
| `<name>.timer` | **wann** es getan wird |

`Persistent=true` im Timer holt Laeufe nach, die ausgefallen sind, weil der
Rechner zu dem Zeitpunkt aus war. Auf einem Rechner, der nicht durchlaeuft,
ist das der entscheidende Unterschied zu cron.

## Shell-Skripte

| Zeile | Zweck |
|---|---|
| `set -euo pipefail` | Bei Fehlern abbrechen statt weiterlaufen |
| `set -e` | Abbruch bei jedem fehlgeschlagenen Befehl |
| `set -u` | Nicht gesetzte Variable ist ein Fehler |
| `set -o pipefail` | Ein Fehler mitten in einer Pipe faellt nicht unter den Tisch |

Eigenen Projektordner im Skript ermitteln, damit es von ueberall aufrufbar ist:

```bash
PROJEKT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
```

**Achtung bei `pipefail`:** Befehle, die absichtlich frueh aufhoeren zu lesen
(`head`, `grep -q`, `tail`), loesen bei ihrem Vorgaenger `SIGPIPE` aus —
Exit-Status 141. Mit `pipefail` gilt die ganze Pipe dann als gescheitert,
obwohl nichts kaputt ist. Siehe Troubleshooting #3.

## Netzwerkdiagnose (hinter einem Proxy)

| Befehl | Zweck |
|---|---|
| `env \| grep -i proxy` | Proxy-Variablen der aktuellen Shell |
| `curl -I <url>` | Nur die Kopfzeilen abrufen |
| `curl --noproxy '*' -I <url>` | Einmalig am Proxy vorbei |
| `getent hosts <name>` | Namensauflösung prüfen |

`ping` funktioniert hinter einem HTTP-Proxy grundsätzlich nicht (ICMP wird nicht
weitergeleitet) — das ist kein Befund.

Antwortet `Server: squid` oder steht ein `Via:`-Header in der Antwort, kommt sie
vom Proxy und nicht vom eigentlichen Ziel.

## Linux — was hier gebraucht wurde

| Befehl | Zweck |
|---|---|
| `id` | Gruppen des **laufenden Prozesses** (beim Login eingefroren) |
| `id -nG <user>` | Gruppen laut aktueller Benutzerdatenbank |
| `newgrp <gruppe>` | Neue Shell mit zusätzlicher Gruppe, ohne Neuanmeldung |
| `ls -l <datei>` | Rechte, Besitzer, Gruppe |
| `sudo tee <datei>` | Als root in eine Datei schreiben (auch mit `>>` via `-a`) |

Dateirechte lesen: `srw-rw---- root docker`
→ Typ `s` (Socket), Besitzer `rw-`, Gruppe `rw-`, Rest `---` = 660

## Git

| Befehl | Zweck |
|---|---|
| `git init` | Repository anlegen |
| `git branch -m main` | Branch umbenennen |
| `git status --short` | Was hat sich geändert? |
| `git add <pfad>` | Änderungen zum Commit vormerken |
| `git commit -m "..."` | Commit erstellen |
| `git log --oneline` | Historie kompakt |
| `git checkout -- <datei>` | Datei auf den letzten Commit zurücksetzen |
| `git show <commit>:<datei>` | Eine Datei aus einem alten Commit ansehen |

## Benutzer und Nummern (Etappe 9)

Linux verwaltet Benutzer über **Nummern**, nicht über Namen. Die Nummer heißt
**UID** (User ID). Der Name steht nur in der Textdatei `/etc/passwd`, damit
Menschen nicht mit Zahlen hantieren müssen. `root` ist schlicht die Nummer 0.

| Befehl | Zweck |
|---|---|
| `id` | Meine eigene Nummer und Gruppen |
| `id <benutzer>` | Nummer eines anderen Benutzers |
| `grep ':1000:' /etc/passwd` | Welcher Name gehört zu Nummer 1000? |
| `ls -l` | Dateibesitzer als **Name** |
| `ls -ln` | Dateibesitzer als **Nummer** — bei Containern das Ehrlichere |

Dateirechte lesen, am Beispiel `-rw-------` (kurz: „600"):

```
-  rw-  ---  ---
│   │    │    └─ alle anderen: nichts
│   │    └────── Gruppe:       nichts
│   └─────────── Besitzer:     lesen, schreiben
└─────────────── Typ (- Datei, d Verzeichnis, l Verweis, s Socket)
```

## Wer läuft als wem? (Etappe 9)

| Befehl | Zeigt |
|---|---|
| `docker top <container> -o user,pid,args` | Die **tatsächlich laufenden** Prozesse, aus Sicht des Hosts |
| `docker compose exec <dienst> id` | Als wem ein **neu gestarteter** Prozess im Container läuft |
| `ps -o user,pid,comm` (im Container) | Dieselben Prozesse, aus Sicht des Containers |

Die letzten beiden zeigen für denselben Prozess oft **verschiedene Namen**:

```
docker top    →  message+  nginx: worker process     (Host kennt 101 so)
im Container  →  nginx     nginx: worker process     (Image kennt 101 so)
```

Grund: Es gibt nur einen Nummernraum, aber jede Seite schlägt die Nummer in
ihrer eigenen `/etc/passwd` nach. **Die Nummer zählt, der Name ist nur ein
Aufkleber.**

Vorsicht bei `exec`: Es startet einen *neuen* Prozess, und zwar als dem im
Image hinterlegten Benutzer. Das kann root sein, obwohl der eigentliche Dienst
längst heruntergestuft wurde. `docker top` lügt nicht.

## Capabilities — root in Einzelteilen

Die Nummer 0 ist für sich genommen bedeutungslos. Die Macht steckt in rund 40
Einzelerlaubnissen des Kernels, die sich einzeln wegnehmen lassen.

| Erlaubnis | Bedeutet |
|---|---|
| `DAC_OVERRIDE` | Dateirechte ignorieren — *das* ist „root darf alles" |
| `DAC_READ_SEARCH` | Dasselbe, aber nur lesend. Schwächer, meist ausreichend |
| `CHOWN` | Ändern, wem eine Datei gehört |
| `SETUID` / `SETGID` | Eigene Benutzer-/Gruppennummer wechseln |
| `NET_BIND_SERVICE` | Ports unter 1024 belegen |
| `NET_ADMIN` | Netzwerk konfigurieren — selten nötig |
| `SYS_ADMIN` | Sammelbecken, faktisch wieder volles root. Warnsignal |

```yaml
# In der docker-compose.yml
cap_drop:  [ALL]                  # erst alles wegnehmen
cap_add:   [CHOWN, SETUID, SETGID]   # dann einzeln zurückgeben
security_opt:
  - no-new-privileges:true        # kostet nichts, immer setzen
```

`no-new-privileges` verhindert, dass ein Prozess später mehr Rechte bekommt,
als er beim Start hatte — auch nicht über ein `setuid`-Programm.

| Befehl | Zweck |
|---|---|
| `docker compose exec <d> grep CapEff /proc/1/status` | Was hat der Hauptprozess **wirklich**? |
| `capsh --decode=0x4c5` | Die Zahl in Namen übersetzen (Paket `libcap2-bin`) |
| `docker inspect <c> --format '{{.HostConfig.CapAdd}} {{.HostConfig.CapDrop}}'` | Was wurde konfiguriert? |
| `docker inspect <c> --format '{{.HostConfig.Privileged}}'` | Läuft privilegiert? (sollte `false` sein) |
| `docker run --rm --cap-drop ALL --cap-add X <image>` | Einzeln ausprobieren |

Der Kernel führt die Erlaubnisse eines Prozesses als eine Zahl, in der jedes
Bit für eine Erlaubnis steht. `CapEff: 0` heißt: keine einzige.

```
$ docker compose exec nginx grep CapEff /proc/1/status
CapEff: 00000000000004c5
$ capsh --decode=0x4c5
cap_chown, cap_dac_read_search, cap_setgid, cap_setuid, cap_net_bind_service
```

**Vorgehen zum Herausfinden, was ein Dienst braucht:** erst alles wegnehmen,
dann einzeln zurückgeben. Nichts nachschlagen — die Fehlermeldung nennt jedes
Mal den abgelehnten Kernel-Befehl:

| Meldung beim Start | Fehlt |
|---|---|
| `chown(...) failed (1: Operation not permitted)` | `CHOWN` |
| `setuid(N) failed` / `setgid(N) failed` | `SETUID` / `SETGID` |
| `bind() to 0.0.0.0:80 failed (13: Permission denied)` | `NET_BIND_SERVICE` |
| `fopen(...) Permission denied` bei fremder Datei | `DAC_READ_SEARCH` (lesen) bzw. `DAC_OVERRIDE` (auch schreiben) |

## Container vs. virtuelle Maschine — was ist wirklich getrennt?

Eine VM bringt einen **eigenen Kernel** mit. Ein Container nicht — er benutzt
den des Wirtsrechners und ist im Grunde ein normaler Prozess, dem die **Sicht**
beschnitten wurde. Diese Beschränkungen heißen *Namespaces*.

| Prüfung | Befehl | Ergebnis hier |
|---|---|---|
| Kernel | `uname -r` innen und außen | **identisch** — der entscheidende Punkt |
| Prozesse | `ls /proc \| grep -c '^[0-9]'` | 14 im Container, 290 auf dem Host |
| Rechnername | `hostname` | `1af9f484abdf` vs. `ubuntu2404vbox` |
| Dateisystem | `ls /` | eigenes Wurzelverzeichnis |
| Ports unter 1024 | `cat /proc/sys/net/ipv4/ip_unprivileged_port_start` | Host `1024`, Container `0` — Docker hebt die Regel im Container auf |

Getrennt ist die Sicht, nicht die Maschine. Und die Trennung lässt sich
aufheben: `-v /:/host` reicht das Dateisystem des Hosts hinein, `--pid=host`
dessen Prozesse, `--privileged` hebt praktisch alles auf. Deshalb ist die
Mitgliedschaft in der Gruppe `docker` gleichbedeutend mit root — in E1 nicht
nur beschrieben, sondern ausgeführt und belegt.

## Wer hält eigentlich einen Port?

| Befehl | Zweck |
|---|---|
| `ss -tlnp` | Alle lauschenden Ports. Den Prozessnamen zeigt es nur für eigene Prozesse |
| `ps -eo user,args \| grep docker-proxy` | Welcher Benutzer hält die von Docker veröffentlichten Ports |
| `cat /proc/sys/net/ipv4/ip_unprivileged_port_start` | Ab welcher Nummer darf ein Nicht-Root lauschen |

Die Ports 1 bis 1023 sind weltweit fest vergeben (80 Web, 443 Web
verschlüsselt, 22 SSH, 25 Mail) und deshalb dem Systemverwalter vorbehalten.
Bei `docker compose up` belegt sie nicht der eigene Benutzer, sondern
`docker-proxy` als root:

```
$ ps -eo user,args | grep docker-proxy
root  /usr/bin/docker-proxy ... -host-port 80 ...
```

Das fällt im Alltag nie auf — erst wenn der root-Dienst dazwischen wegfällt,
etwa bei Rootless Docker. Siehe E1.

## Healthchecks — Lebenszeichen

Ein kleines Kommando, das Docker regelmäßig ausführt, um zu fragen: arbeitet
der Dienst? Das Ergebnis erscheint in `docker compose ps` als `(healthy)`.

```yaml
healthcheck:
  test: ["CMD-SHELL", "pg_isready -U postgres -d wiki"]
  interval: 10s       # Abstand zwischen zwei Prüfungen
  timeout: 5s         # ab wann eine Prüfung als gescheitert gilt
  retries: 5          # so viele Fehlschläge in Folge → "unhealthy"
  start_period: 30s   # Schonfrist beim Start — zählt NICHT mit
```

`start_period` wird am häufigsten missverstanden: Es ist kein Intervall,
sondern eine Anlaufzeit. Ohne sie wäre ein langsam startender Dienst schon
`unhealthy`, bevor er eine Chance hatte.

`CMD` führt direkt aus, `CMD-SHELL` schickt es durch `/bin/sh` — nötig für
Pipes, `&&` oder Variablen.

Das Prüfkommando muss **im Image vorhanden sein**, sonst steht der Container
dauerhaft auf `unhealthy`. Vorher nachsehen:

```bash
docker compose exec <dienst> sh -c 'command -v curl wget nc'
```

Hier gefunden: `nginx:1.27` hat `curl`, aber **kein** `wget` und **kein** `nc`.

| Befehl | Zweck |
|---|---|
| `docker compose ps` | Spalte STATUS: `(healthy)`, `(unhealthy)`, `(health: starting)` |
| `docker inspect <c> --format '{{.State.Health.Status}}'` | Nur der Zustand |
| `docker inspect <c> --format '{{json .State.Health}}' \| jq` | Zustand **plus Protokoll der letzten Läufe mit Ausgabe** |
| `docker inspect <c> --format '{{.Config.Healthcheck.Test}}'` | Was wird überhaupt geprüft? |

Startreihenfolge steuern:

```yaml
depends_on:
  db:
    condition: service_healthy   # wartet, bis der Healthcheck grün ist
  wiki:
    condition: service_started   # wartet nur, bis der Container läuft
```

Der Unterschied wird beim Start sichtbar:

```
Container webserver-db-1  Waiting     <- nur bei service_healthy
Container webserver-db-1  Healthy
```

**Wichtig:** Docker Compose startet einen `unhealthy` gewordenen Container
**nicht** neu. Der Zustand wird sichtbar gemacht, nicht behoben.
`restart: unless-stopped` greift nur, wenn ein Programm tatsächlich *endet* —
ein hängender Prozess wird davon nicht erfasst.

## Logs lesen

| Befehl | Zweck |
|---|---|
| `docker compose logs <dienst>` | Alles |
| `docker compose logs --tail 20 <dienst>` | Nur das Ende — meist das Interessante |
| `docker compose logs -f <dienst>` | Mitlaufen lassen (Abbruch mit Strg+C) |
| `docker compose logs --since 10m` | Letzte zehn Minuten |
| `docker compose logs -t` | Mit Zeitstempeln |
| `docker compose logs \| grep -iE 'error\|emerg\|fatal'` | Gezielt nach Fehlern |

Bei einer Neustartschleife (`Restarting (1) 3 seconds ago`) steht die Ursache
immer **direkt vor** dem Neustart. `--tail` zeigt sie, ohne alle vorherigen
Durchläufe mitzulesen.

Meldungsstufen bei nginx:

| Stufe | Bedeutet |
|---|---|
| `[emerg]` | Start wird abgebrochen — hier liegt die Ursache einer Neustartschleife |
| `[error]` | Eine einzelne Anfrage ist gescheitert, nginx läuft weiter |
| `[warn]` | Hinweis, kein Fehler |
