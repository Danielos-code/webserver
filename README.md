# Persönliches Wiki mit Docker

Ein selbst gehostetes Wiki auf Basis von **Nginx**, **Wiki.js** und
**PostgreSQL**, vollständig in Docker-Containern. Ein Befehl startet den
gesamten Stack.

Entstanden als Lernprojekt: Ziel war nicht nur ein laufendes Wiki, sondern
Docker, Container-Netzwerke, Volumes, Reverse Proxy, TLS und Datensicherung
praktisch zu verstehen.

Dieses Repo ist nicht geradlinig entstanden. Manches hat nicht auf Anhieb
funktioniert, manches hat sich hingezogen, und einiges, was ich vorher für
richtig hielt, war falsch. Diese Stellen sind nicht weggeräumt, sondern
festgehalten, jeweils mit dem Weg zur Ursache: im
[Troubleshooting-Log](docs/troubleshooting.md), in den
[Bruchtests](docs/bruchtests.md) und in der
[Commit-Historie](#die-commit-historie-lesen).

![Das laufende Wiki im Browser: links die Seitenleiste mit den Artikeln, in der Mitte das Inhaltsverzeichnis, rechts der Artikel „Datenschutz“](docs/bilder/bildschirmfoto-wiki.png)

---

## Architektur

```mermaid
flowchart LR
    B[Browser]
    subgraph docker["Docker-Netzwerk  webserver_default"]
        N["nginx<br/>Reverse Proxy<br/>Port 80 / 443"]
        W["wiki<br/>Wiki.js<br/>Port 3000"]
        D["db<br/>PostgreSQL<br/>Port 5432"]
    end
    V[("Volume<br/>wiki-db-data")]

    B -->|HTTPS| N
    N -->|HTTP| W
    W -->|SQL| D
    D --- V
```

Von außen erreichbar ist ausschließlich **nginx**. Wiki.js und PostgreSQL haben
keine Portfreigabe und sind nur innerhalb des Docker-Netzwerks ansprechbar.

| Dienst | Image | Aufgabe |
|---|---|---|
| `nginx` | `nginx:1.27` | Nimmt Anfragen entgegen, terminiert TLS, leitet weiter |
| `wiki` | `requarks/wiki:2` | Die Wiki-Anwendung |
| `db` | `postgres:18` | Datenhaltung |

Ausführlichere Ablaufdiagramme: [`docs/diagramme/`](docs/diagramme/)

---

## Voraussetzungen

- **Docker Engine** mit Compose-Plugin (Linux) oder **Docker Desktop**
  (Windows/macOS)
- **OpenSSL** für das lokale Zertifikat (auf den meisten Systemen vorhanden)
- **Git**

Prüfen:

```bash
docker --version
docker compose version
openssl version
```

---

## Einrichtung — Schritt für Schritt

### 1. Repository holen

```bash
git clone https://github.com/Danielos-code/webserver.git
cd webserver
```

### 2. Zugangsdaten festlegen

Die echten Werte liegen in `.env`, die **nicht** im Repository ist. Als
Vorlage dient `.env.example`:

```bash
cp .env.example .env
```

Dann `.env` öffnen und ein eigenes Passwort eintragen:

```
DB_PASSWORD=ein-eigenes-sicheres-passwort
```

> Dieses Passwort wird beim **ersten** Start in der Datenbank angelegt. Wird es
> später geändert, muss die Datenbank neu aufgesetzt oder das Passwort dort
> ebenfalls geändert werden.

Braucht der Rechner einen HTTP-Proxy, um ins Internet zu kommen, gehört
dessen Adresse ebenfalls in die `.env`:

```
WIKI_PROXY=http://proxy.firmennetz.intern:3128
```

Sonst kann Wiki.js seine Sprachpakete nicht laden und zeigt Platzhalter wie
`header.search` statt Beschriftungen ([Troubleshooting #7](docs/troubleshooting.md)).

### 3. TLS-Zertifikat erzeugen

Für HTTPS wird ein Zertifikat gebraucht. Das Skript erzeugt ein selbst
ausgestelltes Zertifikat für `localhost`:

```bash
./scripts/zertifikat-erstellen.sh
```

Ergebnis: `nginx/certs/wiki.crt` und `nginx/certs/wiki.key`. Beide sind
ebenfalls nicht im Repository.

> **Dieser Schritt darf nicht übersprungen werden.** Fehlt das Verzeichnis,
> legt Docker es beim Start leer an, und nginx bricht mit
> `cannot load certificate` ab und startet in einer Schleife neu.

### 4. Starten

```bash
docker compose up -d
```

Beim ersten Start dauert es etwa eine Minute, bis Wiki.js die Datenbank
eingerichtet hat. Der Fortschritt lässt sich mitlesen:

```bash
docker compose logs -f wiki
```

### 5. Wiki einrichten

Im Browser öffnen:

```
https://localhost
```

Der Browser warnt vor dem Zertifikat — das ist bei einem selbst ausgestellten
Zertifikat zu erwarten und kein Fehler. Die Verbindung ist verschlüsselt, nur
nicht durch eine Zertifizierungsstelle beglaubigt. Über *Erweitert →
fortfahren* geht es weiter.

Anschließend führt Wiki.js durch die Ersteinrichtung: Administrator-Konto
anlegen, fertig.

### 6. Automatische Sicherung einrichten (optional, empfohlen)

```bash
sudo cp systemd/wiki-backup.service systemd/wiki-backup.timer /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now wiki-backup.timer
```

Prüfen, wann der nächste Lauf ansteht:

```bash
systemctl list-timers wiki-backup.timer
```

Die Pfade in `wiki-backup.service` gehen von `/home/admini/Projekte/webserver`
aus und müssen gegebenenfalls angepasst werden.

---

## Betrieb

| Aufgabe | Befehl |
|---|---|
| Starten | `docker compose up -d` |
| Stoppen | `docker compose down` |
| Status | `docker compose ps` — Spalte STATUS zeigt `(healthy)` |
| Logs mitlesen | `docker compose logs -f` |
| Logs eines Dienstes | `docker compose logs --tail 20 wiki` |
| Warum ist ein Dienst ungesund? | `docker inspect webserver-wiki-1 --format '{{json .State.Health}}'` |
| Nginx-Konfiguration prüfen | `docker compose exec nginx nginx -t` |
| Nginx-Konfiguration neu laden | `docker compose exec nginx nginx -s reload` |
| Neuere Images holen | `docker compose pull && docker compose up -d` |

> **Achtung:** `docker compose down -v` löscht zusätzlich die Volumes des
> Projekts — und damit **die gesamte Datenbank**. Seit Etappe 8 wird
> `wiki-db-data` von Compose verwaltet (vorher `external: true`), damit es auf
> einer neuen Maschine nicht von Hand angelegt werden muss. Der Preis dafür ist
> genau diese Gefahr. Der Schutz dagegen ist die tägliche Sicherung, nicht eine
> Zeile in der Compose-Datei.

### Zustand der Dienste

Alle drei Container melden selbst, ob sie arbeitsfähig sind:

```
$ docker compose ps
SERVICE   STATUS
db        Up 2 minutes (healthy)
nginx     Up 2 minutes (healthy)
wiki      Up 2 minutes (healthy)
```

| Dienst | Geprüft wird |
|---|---|
| `db` | `pg_isready` — nimmt PostgreSQL Verbindungen an? |
| `wiki` | `/healthz` von Wiki.js |
| `nginx` | `/healthz` aus `nginx/default.conf` |

Wiki.js startet erst, wenn die Datenbank `healthy` meldet — nicht schon, wenn
ihr Container läuft.

> Ein Container, der `unhealthy` wird, wird von Compose **nicht** automatisch
> neu gestartet. Der Zustand wird sichtbar gemacht, nicht behoben.

### Sicherheit

Jeder Container läuft mit so wenig Rechten wie möglich. Der Gedanke dahinter:
Falls jemand über eine Lücke in eine Anwendung einbricht, soll er dort so
wenig anrichten können wie möglich.

Linux verteilt die Macht von `root` nicht am Stück, sondern als rund 40
einzelne Erlaubnisse — Dateirechte übergehen, Besitzer ändern, kleine Ports
belegen und so weiter. Sie lassen sich einzeln wegnehmen.

| Dienst | Läuft als Benutzer | Erlaubnisse |
|---|---|---|
| `wiki` | `node`, nicht root | **keine einzige** |
| `db` | `postgres`, nicht root | Standard — das Startskript des Images braucht sie |
| `nginx` | Hauptprozess root, Arbeitsprozesse `nginx` | **5 von rund 40** |

Der nginx-Hauptprozess muss root sein: Er stuft seine Arbeitsprozesse auf
einen harmlosen Benutzer herunter, und genau das darf nur root.

Zusätzlich ist überall gesetzt, dass kein Prozess später mehr Rechte bekommen
kann, als er beim Start hatte (`no-new-privileges`).

Nachprüfen lässt sich das so — die Zahl ist eine Bitliste der Erlaubnisse:

```bash
$ docker compose exec nginx grep CapEff /proc/1/status
CapEff: 00000000000004c5

$ capsh --decode=0x4c5
cap_chown, cap_dac_read_search, cap_setgid, cap_setuid, cap_net_bind_service
```

Bei `wiki` steht dort `0`.

Wie diese fünf ermittelt wurden und warum es genau diese sind:
[E13](docs/entscheidungen.md) · [Troubleshooting #5](docs/troubleshooting.md)

### Sicherung

```bash
./scripts/backup.sh                    # Sicherung jetzt erstellen
./scripts/restore.sh                   # vorhandene Sicherungen auflisten
./scripts/restore.sh backup/wiki-….sql.gz   # zurückspielen
```

Sicherungen liegen in `backup/` (nicht im Repository), werden täglich erzeugt
und 14 Tage aufbewahrt. Das Restore-Skript fragt vor dem Überschreiben nach und
sichert zuvor den aktuellen Stand.

**Hinweis:** Die Sicherungen liegen auf derselben Festplatte wie die Daten. Für
einen echten Schutz gehört mindestens eine Kopie an einen anderen Ort.

### Inhalte zwischen zwei Rechnern umziehen

Jede Installation hat ihre eigene Datenbank. Wer auf beiden Rechnern denselben
Inhalt haben will, zieht ihn per Dump um.

**Auf dem Quellrechner:**

```bash
./scripts/backup.sh
ls -1t backup/*.sql.gz | head -1        # zeigt die neueste Sicherung
```

Die Datei auf den Zielrechner bringen — USB-Stick, Netzlaufwerk, E-Mail. Sie
ist rund 16 KB groß.

**Auf dem Zielrechner:**

```bash
./scripts/restore.sh backup/wiki-….sql.gz
```

Das Skript fragt vor dem Überschreiben nach und sichert zuvor den dortigen
Stand.

> Der Dump enthält **alles**: Artikel, Benutzerkonten, Einstellungen. Nach dem
> Einspielen gelten auf dem Zielrechner die Zugangsdaten des Quellrechners.

---

## Projektstruktur

```
.
├── docker-compose.yml          Der komplette Stack
├── .env                        Echte Zugangsdaten (nicht im Repo)
├── .env.example                Vorlage dafür
├── nginx/
│   ├── default.conf            Reverse Proxy und TLS
│   └── certs/                  Zertifikat (nicht im Repo)
├── scripts/
│   ├── backup.sh               Sicherung erstellen und aufräumen
│   ├── restore.sh              Sicherung zurückspielen
│   └── zertifikat-erstellen.sh Selbst ausgestelltes Zertifikat
├── systemd/
│   ├── wiki-backup.service     Was getan wird
│   └── wiki-backup.timer       Wann es getan wird
├── backup/                     Sicherungen (nicht im Repo)
└── docs/
    ├── entscheidungen.md       Getroffene Festlegungen mit Begründung
    ├── troubleshooting.md      Aufgetretene Probleme und ihre Diagnose
    ├── bruchtests.md           Absichtlich herbeigeführte Fehler, je Etappe
    ├── bilder/                 Bildschirmfoto für diese README
    ├── befehle.md              Befehlsreferenz
    └── diagramme/              PlantUML-Ablaufdiagramme
```

---

## Dokumentation

| Datei | Inhalt |
|---|---|
| [`docs/entscheidungen.md`](docs/entscheidungen.md) | Warum etwas so gebaut ist — mit den verworfenen Alternativen |
| [`docs/troubleshooting.md`](docs/troubleshooting.md) | Echte Probleme aus dem Aufbau, mit Diagnoseweg |
| [`docs/bruchtests.md`](docs/bruchtests.md) | Pro Etappe ein absichtlich herbeigeführter Fehler, mit gemessener Ausgabe |
| [`docs/befehle.md`](docs/befehle.md) | Befehlsreferenz zu Docker, PostgreSQL, systemd, Linux, Git |
| [`LERNPLAN.md`](LERNPLAN.md) | Der Aufbauplan, nach dem das Projekt entstanden ist |

### Die Commit-Historie lesen

Die Historie ist nicht nachträglich geglättet. Sie zeigt den tatsächlichen
Verlauf, einschließlich der Umwege.

- Commits zu einer Etappe aus dem [Lernplan](LERNPLAN.md) beginnen mit ihr,
  z.B. `Etappe 9: ...`. Ein Commit mit `... abgeschlossen` schließt eine
  Etappe ab. Commits ohne Etappe sind Arbeiten quer durchs Projekt, etwa
  `Interne Hostnamen anonymisiert`.
- Die Reihenfolge folgt nicht der Nummerierung. 5a und 5b wurden nachträglich
  eingeschoben und entstanden nach Etappe 7, Etappe 6 (Geheimnisse) wurde in
  Etappe 4 vorgezogen ([E5](docs/entscheidungen.md)).
- Nachträge heißen so. `Etappe 9: Bruchtest nachgeholt, E1 ist jetzt belegt
  statt behauptet` ergänzt eine Etappe, die schon als abgeschlossen galt.
- Wo vorher etwas nur behauptet war und später gemessen wurde, steht das in
  den Dokumenten dabei.

---

## Häufige Probleme

| Symptom | Ursache | Lösung |
|---|---|---|
| `nginx: cannot load certificate` | Zertifikat fehlt | `./scripts/zertifikat-erstellen.sh` |
| `DB_PASSWORD fehlt` | keine `.env` | `cp .env.example .env` und ausfüllen |
| `502 Bad Gateway` | Wiki.js läuft nicht | `docker compose logs wiki` |
| Browser warnt vor dem Zertifikat | selbst ausgestellt | erwartetes Verhalten, siehe Schritt 5 |
| `nginx` startet in einer Schleife, Log zeigt `Permission denied` beim Schlüssel | fehlende Capability `DAC_READ_SEARCH` | [Troubleshooting #5](docs/troubleshooting.md) |
| Änderung an `nginx/default.conf` wirkt nicht, obwohl `reload` erfolgreich war | Container hält noch die alte Datei fest | `docker compose restart nginx`, siehe [Troubleshooting #6](docs/troubleshooting.md) |
| Oberfläche zeigt `header.search`, `page.toc` usw. | Sprachpakete nicht geladen, meist wegen Proxy | `WIKI_PROXY` in `.env` setzen, [Troubleshooting #7](docs/troubleshooting.md) |
| Dienst steht auf `unhealthy` | Healthcheck schlägt fehl | `docker inspect <container> --format '{{json .State.Health}}'` zeigt die letzten Läufe mit Ausgabe |

Weitere, ausführlich dokumentierte Fälle in
[`docs/troubleshooting.md`](docs/troubleshooting.md).
