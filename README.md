# Persönliches Wiki mit Docker

Ein selbst gehostetes Wiki auf Basis von **Nginx**, **Wiki.js** und
**PostgreSQL**, vollständig in Docker-Containern. Ein Befehl startet den
gesamten Stack.

Entstanden als Lernprojekt: Ziel war nicht nur ein laufendes Wiki, sondern
Docker, Container-Netzwerke, Volumes, Reverse Proxy, TLS und Datensicherung
praktisch zu verstehen. Die getroffenen Entscheidungen und die unterwegs
aufgetretenen Probleme sind in [`docs/`](docs/) dokumentiert.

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
| Status | `docker compose ps` |
| Logs mitlesen | `docker compose logs -f` |
| Logs eines Dienstes | `docker compose logs wiki` |
| Nginx-Konfiguration prüfen | `docker compose exec nginx nginx -t` |
| Nginx-Konfiguration neu laden | `docker compose exec nginx nginx -s reload` |
| Neuere Images holen | `docker compose pull && docker compose up -d` |

> `docker compose down -v` löscht zusätzlich die Volumes des Projekts. Das
> Datenbank-Volume ist als `external` deklariert und dadurch geschützt —
> Vorsicht ist trotzdem angebracht.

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
ist rund 16 KB gross.

**Auf dem Zielrechner:**

```bash
./scripts/restore.sh backup/wiki-….sql.gz
```

Das Skript fragt vor dem Ueberschreiben nach und sichert zuvor den dortigen
Stand.

> Der Dump enthaelt **alles**: Artikel, Benutzerkonten, Einstellungen. Nach dem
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
    ├── befehle.md              Befehlsreferenz
    └── diagramme/              PlantUML-Ablaufdiagramme
```

---

## Dokumentation

| Datei | Inhalt |
|---|---|
| [`docs/entscheidungen.md`](docs/entscheidungen.md) | Warum etwas so gebaut ist — mit den verworfenen Alternativen |
| [`docs/troubleshooting.md`](docs/troubleshooting.md) | Echte Probleme aus dem Aufbau, mit Diagnoseweg |
| [`docs/befehle.md`](docs/befehle.md) | Befehlsreferenz zu Docker, PostgreSQL, systemd, Linux, Git |
| [`LERNPLAN.md`](LERNPLAN.md) | Der Aufbauplan, nach dem das Projekt entstanden ist |

---

## Häufige Probleme

| Symptom | Ursache | Lösung |
|---|---|---|
| `nginx: cannot load certificate` | Zertifikat fehlt | `./scripts/zertifikat-erstellen.sh` |
| `DB_PASSWORD fehlt` | keine `.env` | `cp .env.example .env` und ausfüllen |
| `502 Bad Gateway` | Wiki.js läuft nicht | `docker compose logs wiki` |
| Browser warnt vor dem Zertifikat | selbst ausgestellt | erwartetes Verhalten, siehe Schritt 5 |

Weitere, ausführlich dokumentierte Fälle in
[`docs/troubleshooting.md`](docs/troubleshooting.md).
