# Lernplan — Persönliches Wiki mit Docker

> Ein selbst gehostetes Wiki (Nginx → Wiki.js → PostgreSQL) als Lernvehikel für
> Docker, Linux, Netzwerke, SQL und Git.

## Ziel

Zwei gleichrangige Ergebnisse:

1. **Verstehen** — Docker, Container-Netzwerke, Volumes, Linux und SQL nicht nur
   theoretisch kennen, sondern praktisch beherrschen.
2. **Nachweisen** — ein Repository, das in Bewerbungen zeigbar ist und belegt,
   dass hier gedacht und nicht abgeschrieben wurde.

## Rahmenbedingungen

- Zielsysteme: Ubuntu 24.04 (primär) und Windows-Laptop (via WSL2)
- Ausgangslage: Theoriewissen vorhanden, praktische Erfahrung nicht
- Arbeitsweise: geführt-erklärend mit sokratischem Einschlag

## Methode

Der Plan entstand aus einer Sammlung von rund 40 eigenen Fragen, geclustert in
fünf Bereiche:

| Bereich | Kernfragen |
|---|---|
| Bausteine | Was ist Nginx, warum drei Container, was macht wer |
| Netzwerk | Wie reden Container, warum `postgres` statt `localhost` |
| Sicherheit | Container vs. VM, root, Secrets, Vertrauen in Images |
| Betrieb & Daten | Volumes, Backup, Restore, Intervall, Datenverlust |
| Portabilität & Nachweis | Zwei Maschinen, WSL2, was ins Repo gehört |

Der Stack wird **von unten nach oben** gebaut (Datenbank → Anwendung →
Webserver), damit jede Schicht aus einem vorher selbst gespürten Bedürfnis
entsteht. Docker Compose kommt bewusst **erst später** — zuerst wird alles von
Hand gestartet.

Jede Etappe folgt demselben Takt:

> **Bauen** → **Kaputtmachen** → **Diagnostizieren** → **Festhalten**

Der letzte Takt verbindet beide Ziele: die Commit-Historie ist der Lernnachweis.

---

## Etappen

### Etappe 0 — Bühne bauen
**Bauen:** Docker Engine installieren, `docker run hello-world`, Git-Repo anlegen.
**Bruchtest:** `docker ps` ohne laufenden Daemon.
**Beantwortet:** Was installiere ich da eigentlich? Warum braucht Windows
„Docker Desktop" und Linux nicht?

### Etappe 1 — Image ≠ Container
**Bauen:** Nginx nackt starten. Port-Mapping, `-d`, `logs`, `exec -it`, Datei im
Container anlegen, Container löschen, neu starten.
**Bruchtest:** Port bereits belegt. Angelegte Datei ist weg.
**Beantwortet:** Image = Vorlage, Container = Instanz. Warum ist `localhost` im
Container nicht mein Rechner?

### Etappe 2 — Daten überleben lassen
**Bauen:** PostgreSQL starten, per `psql` verbinden, Tabelle anlegen, Zeilen
einfügen. Container löschen → Daten weg. Erneut mit Volume → Daten bleiben.
**Bruchtest:** Der Datenverlust, absichtlich herbeigeführt.
**Beantwortet:** Was ist ein Volume? Wo liegen die Daten physisch? Named Volume
vs. Bind Mount?

### Etappe 3 — Zwei Container reden miteinander
**Bauen:** Wiki.js hinzufügen, mit PostgreSQL verbinden, eigenes Docker-Netzwerk.
**Bruchtest:** Wiki.js auf `localhost` zeigen lassen → Verbindungsfehler lesen
und erklären.
**Beantwortet:** Warum funktioniert `postgres` als Hostname? Wer betreibt diesen
DNS? Wie kommt der Browser in dieses Netz?
**Meilenstein:** Das Wiki läuft zum ersten Mal.

### Etappe 4 — Docker Compose
**Bauen:** Alle Handbefehle in eine `docker-compose.yml` übersetzen.
**Bruchtest:** `docker compose down` vs. `down -v`.
**Beantwortet:** Warum Compose? Was bedeutet „deklarativ"?

### Etappe 5 — Nginx davor
**Bauen:** Nginx als Reverse Proxy, Wiki.js-Port nach außen schließen.
**Bruchtest:** Port 3000 direkt aufrufen → nicht mehr erreichbar.
**Beantwortet:** Was ist Nginx genau und wozu ein Webserver vor einer Anwendung,
die selbst einen mitbringt?

### Etappe 5a — HTTPS

*Nachträglich ergänzt, auf eigenen Wunsch.*

**Bauen:** Ein selbst ausgestelltes Zertifikat erzeugen, Nginx auf Port 443
umstellen, Anfragen auf Port 80 dorthin umleiten.
**Bruchtest:** Die Warnung des Browsers — und die Frage, warum sie erscheint,
obwohl die Verbindung tatsächlich verschlüsselt ist.
**Beantwortet:** Was leistet ein Zertifikat eigentlich? Wer ist eine
Zertifizierungsstelle und warum vertraut mein Browser ihr? Warum genügt
Verschlüsselung allein nicht? Wieso bleibt die Strecke zwischen Nginx und
Wiki.js unverschlüsselt, und ist das schlimm?
**Wichtig:** Der private Schlüssel darf niemals ins Repository.

### Etappe 5b — Caching

*Nachträglich ergänzt, auf eigenen Wunsch.*

**Bauen:** Einen Zwischenspeicher in Nginx einrichten — zunächst nur für
statische Dateien, die Wiki.js ausliefert.
**Bruchtest:** Denselben Zwischenspeicher versehentlich auf angemeldete
Seitenaufrufe anwenden und sehen, was passiert.
**Beantwortet:** Was darf zwischengespeichert werden und was auf keinen Fall?
Woran erkenne ich, ob eine Antwort aus dem Zwischenspeicher kam? Wie messe ich,
ob es überhaupt etwas gebracht hat?
**Erkenntnis:** Caching ist kein Schalter, den man umlegt, sondern eine
Entscheidung pro Inhalt.

### Etappe 6 — Geheimnisse
**Bauen:** Passwörter nach `.env`, `.gitignore`, `.env.example`.
**Bruchtest:** Ein Passwort committen, löschen und in der Git-Historie
wiederfinden.
**Beantwortet:** Was gehört ins Repo, was nicht? Warum reicht Löschen nicht?

### Etappe 7 — Backup, das diesen Namen verdient
**Bauen:** `pg_dump`, Restore, Backup-Skript, Automatisierung per Cron oder
systemd-Timer.
**Bruchtest:** Datenbank zerstören und ohne Netz wiederherstellen.
**Beantwortet:** Dateikopie vs. Dump? Welches Intervall? Wie viel Datenverlust
ist akzeptabel (RPO)?

### Etappe 8 — Der Umzug auf Windows
**Bauen:** WSL2 + Docker Desktop, `git clone`, `.env` neu anlegen, hochfahren.
**Bruchtest:** Zeilenenden und Pfade.
**Beantwortet:** Was ist maschinenspezifisch, was maschinenegal? Ein Wiki oder
zwei?

### Etappe 9 — Sicherheit & Betrieb
**Bauen:** Image-Tags festnageln statt `latest`, Container als Nicht-Root,
Healthchecks, Restart-Policies, Logs lesen.
**Bruchtest:** Einen Container von innen erkunden — was sieht er vom Host?
**Beantwortet:** Container vs. VM? Wer ist root? Woher kommt ein Image und warum
vertraue ich ihm?

### Etappe 10 — Das Repo zum Portfolio machen
**Bauen:** README mit Architekturdiagramm, Entscheidungsnotizen,
Troubleshooting-Log aus allen Bruchtests, aufgeräumte Historie.
**Beantwortet:** Woran erkennt ein Fremder, ob hier gedacht wurde?

**Was tatsächlich geschah:** Die Bestandsaufnahme ergab, dass sieben
Bruchtests nirgends belegt waren — teils damals gemacht und nicht
festgehalten, 5b bewusst übersprungen. Alle sieben wurden nachgeholt und
gemessen. Drei kamen anders heraus als erwartet: Ein `docker ps` startet den
gestoppten Docker wieder (0), Daten ohne Volume sind nicht gelöscht, sondern
verwaist (2), und der „offensichtliche“ Cache-Fehler trat nur bei bestimmter
Komprimierung auf, lieferte dann aber einem Fremden Administratorrechte (5b).
Beim Nachholen kamen zwei neue Probleme zum Vorschein (Troubleshooting #6
und #7), das zweite erst, als jemand das Wiki von außen ansehen sollte.

Die Historie wurde **nicht** umgeschrieben. Sie zeigt die Umwege, und genau
die sind der Nachweis.

**Antwort auf die Frage:** Nicht am Ergebnis — ein laufendes Wiki lässt sich
auch nach Anleitung bauen. Sondern daran, dass der Weg nicht geradlinig war
und die Umwege festgehalten sind, jeweils mit dem Weg zur Ursache.

### Kür

**Eigener Server — das eigentliche Ziel.** Ein kleiner VPS, von überall
erreichbar, mit einem echten Zertifikat von Let's Encrypt. Damit entfällt die
Frage, welcher der beiden Rechner den „richtigen" Inhaltsbestand hat: es gibt
nur noch einen. Siehe Entscheidung E10.

Dazu passend: eigene Domain · CI/CD mit GitHub Actions · Monitoring ·
Deployment nach Azure.

---

## Die Schleife

Ab Etappe 3 läuft das Wiki. Ab da werden die Etappen **im Wiki selbst**
dokumentiert: Docker lernen, indem man in dem Werkzeug über Docker schreibt, das
man gerade mit Docker gebaut hat.

**Wie es tatsächlich kam:** Die Etappen sind im Repository dokumentiert
(`docs/`), nicht im Wiki. Das Wiki wurde stattdessen für andere Lerninhalte
benutzt — Datenschutz, SQL, Netzplan, UML.
