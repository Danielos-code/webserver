# Entscheidungen

Bewusst getroffene Festlegungen mit Begründung und verworfenen Alternativen.

---

## E1 — Benutzer `admini` wird Mitglied der Gruppe `docker`

**Etappe:** 0 · **Status:** entschieden

### Kontext

Der Docker-Daemon läuft als root und ist über den Socket
`/var/run/docker.sock` erreichbar (`srw-rw---- root docker`, also 660). Ein
normaler Benutzer kommt ohne weiteres nicht an diesen Socket heran.

### Betrachtete Alternativen

| Option | Bewertung |
|---|---|
| Gruppe `docker` | Bequem, Standard auf Entwicklerrechnern |
| Jeder Aufruf mit `sudo` | Hoher Reibungsverlust beim Lernen, kein echter Sicherheitsgewinn, da der Benutzer ohnehin sudo-berechtigt ist |
| Rootless Docker | Sicherer, aber zusätzliche Komplexität bei Netzwerk und Ports |

### Entscheidung

Gruppe `docker`.

### Konsequenz — bewusst akzeptiert

Mitgliedschaft in der Gruppe `docker` entspricht praktisch passwortlosem
root-Zugriff auf das System: Wer dem Daemon Befehle geben darf, kann sich einen
Container mit eingehängtem Host-Dateisystem starten und darin als root arbeiten.

Das ist hier vertretbar, weil es sich um eine VirtualBox-VM zu Lernzwecken
handelt und der Benutzer ohnehin in der Gruppe `sudo` ist. Auf einem
produktiven Server wäre diese Gruppe nicht großzügig zu vergeben; dort wäre
Rootless Docker die naheliegende Wahl.

---

## E2 — Datenbankdaten liegen in einem Named Volume

**Etappe:** 2 · **Status:** entschieden

### Kontext

Ein Container besitzt eine eigene Schreibschicht, die beim Löschen des
Containers verschwindet. Die Wiki-Inhalte liegen aber in PostgreSQL und müssen
jeden Container überleben.

Praktisch nachgewiesen: Tabelle angelegt, Container mit `docker rm -f` entfernt,
neuer Container gestartet — `relation "notizen" does not exist`.

### Betrachtete Alternativen

| Option | Bewertung |
|---|---|
| Nichts angeben | Das postgres-Image deklariert `/var/lib/postgresql` als Volume, Docker legt daher ein **anonymes** Volume an. Die Daten überleben zwar, sind nach dem Löschen des Containers aber verwaist und praktisch nicht wiederfindbar. |
| Bind Mount auf einen Host-Pfad | Pfad ist maschinenspezifisch, verhindert den geplanten Umzug auf Windows (Etappe 8). Ausserdem Rechteprobleme, da PostgreSQL im Container unter eigenem Benutzer läuft. |
| **Named Volume** | Portabel, von Docker verwaltet, eindeutig benannt und wiederfindbar. |

### Entscheidung

Named Volume `wiki-db-data`, eingehängt unter dem vom Image deklarierten Pfad.

```bash
docker volume create wiki-db-data
docker run -d --name db -e POSTGRES_PASSWORD=... \
  -v wiki-db-data:/var/lib/postgresql postgres
```

### Wichtig: Pfad nicht raten

`PGDATA` liegt in PostgreSQL 18 unter `/var/lib/postgresql/18/docker`, nicht
mehr unter dem früher üblichen `/var/lib/postgresql/data`. Der korrekte
Einhängepunkt ist der vom Image deklarierte Pfad. Ermitteln mit:

```bash
docker exec <container> printenv PGDATA
docker inspect <container> --format '{{json .Config.Volumes}}'
```

### Abgrenzung

Als Faustregel für dieses Projekt:

- **Daten**, die die Anwendung selbst verwaltet → Named Volume
- **Konfiguration**, die im Editor bearbeitet und versioniert wird → Bind Mount
  (so später die `nginx.conf` in Etappe 5)

### Offen

Ob ein Dateikopie des Volume-Verzeichnisses ein taugliches Backup ergibt, ist
noch nicht geklärt — siehe Etappe 7.

---

## E3 — Eigenes Docker-Netzwerk statt des Standardnetzwerks

**Etappe:** 3 · **Status:** entschieden

### Kontext

Wiki.js muss PostgreSQL erreichen. Beide laufen in getrennten Containern, also
auf — aus ihrer Sicht — verschiedenen Rechnern.

Erster Versuch mit `DB_HOST=localhost` schlug fehl (`ECONNREFUSED`): `localhost`
bedeutet im Container „der Container selbst", und dort lauscht keine Datenbank.

### Betrachtete Alternativen

| Option | Bewertung |
|---|---|
| IP-Adresse des db-Containers eintragen | Funktioniert, aber die IP vergibt Docker beim Start neu. Nicht reproduzierbar, auf einer anderen Maschine anders. |
| Standardnetzwerk `bridge` benutzen | Dort löst Docker Containernamen **nicht** auf. Nur IP-Adressen möglich — siehe oben. |
| **Eigenes Netzwerk anlegen** | In selbst angelegten Netzwerken löst Dockers eingebauter DNS Containernamen zu IP-Adressen auf. |

### Entscheidung

Eigenes Netzwerk `wiki-net`; alle Container des Projekts hängen dort.
Wiki.js erreicht die Datenbank über `DB_HOST=db`, also über den Containernamen.

```bash
docker network create wiki-net
docker network connect wiki-net db
```

### Konsequenz

Der Verbindungsstring ist maschinenunabhängig und funktioniert unverändert auf
jedem Rechner — Voraussetzung für den Umzug in Etappe 8.

### Nachgewiesen

`wiki`-Container gelöscht und neu erzeugt: Artikel, Login und Einstellungen
waren unverändert vorhanden. Der Anwendungscontainer enthält keine Daten; alles
liegt in PostgreSQL und damit im Volume `wiki-db-data`.

---

## E4 — Docker Compose statt einzelner docker-run-Befehle

**Etappe:** 4 · **Status:** entschieden

### Kontext

Der Stack bestand aus drei getrennten Handgriffen: Netzwerk anlegen, zwei lange
`docker run`-Befehle. Nicht aufgeschrieben, nicht reproduzierbar, fehleranfaellig.

### Entscheidung

Eine `docker-compose.yml` beschreibt den kompletten Stack. Starten und Stoppen
mit `docker compose up -d` und `docker compose down`.

### Details und Begruendungen

**Kein eigener `networks:`-Abschnitt.** Compose legt fuer das Projekt
automatisch ein Netzwerk an, in dem die Services unter ihrem Service-Namen
erreichbar sind. `DB_HOST: db` funktioniert daher unveraendert.

**`volumes: wiki-db-data: external: true`.** Das Volume wurde in Etappe 2 von
Hand angelegt und enthaelt bereits Daten. `external` sagt Compose, es nur zu
benutzen und nicht zu verwalten. Nebeneffekt: auch `docker compose down -v`
loescht es nicht.

**Image-Tags festgenagelt** (`postgres:18`, `requarks/wiki:2`) statt `latest`.
`latest` ist kein Versprechen, sondern nur ein Name, der morgen auf etwas
anderes zeigen kann.

**`restart: unless-stopped`** startet die Container nach Absturz oder Neustart
des Rechners wieder, aber nicht, wenn sie absichtlich gestoppt wurden.

### Offen

`external: true` bedeutet, dass das Volume auf einer neuen Maschine vorher von
Hand angelegt werden muss. Fuer den Umzug in Etappe 8 ist das unguenstig und
wird dort zusammen mit dem Backup-Verfahren aus Etappe 7 neu bewertet.

---

## E5 — Passwoerter in einer .env statt in der Compose-Datei

**Etappe:** 4 (Etappe 6 vorgezogen) · **Status:** entschieden

### Kontext

Die `docker-compose.yml` sollte ins oeffentliche Repository. Sie enthielt das
Datenbank-Passwort im Klartext.

Aus Etappe 3 war bereits bekannt: einmal committet, steht ein Wert dauerhaft in
der Historie. Loeschen genuegt nicht, die Historie muss umgeschrieben werden.
Daher wurde die Aenderung vor dem ersten Commit der Datei vorgenommen.

### Entscheidung

| Datei | Inhalt | Im Repo? |
|---|---|---|
| `.env` | echte Werte dieser Maschine | nein (`.gitignore`) |
| `.env.example` | Vorlage mit Platzhaltern | ja |
| `docker-compose.yml` | nur `${DB_PASSWORD}` | ja |

Compose liest `.env` im Projektverzeichnis von selbst ein.

Die Schreibweise `${DB_PASSWORD:?...}` bricht mit einer verstaendlichen Meldung
ab, wenn die Variable fehlt — statt mit einem Folgefehler aus der Datenbank.

### Konsequenz

Wer das Repository klont, sieht an `.env.example`, welche Werte er braucht,
bekommt aber keine fremden Zugangsdaten.

---

## E6 — Nginx als Reverse Proxy vor Wiki.js

**Etappe:** 5 · **Status:** entschieden

### Kontext

Wiki.js bringt einen eigenen Webserver mit und war unter Port 3000 direkt
erreichbar. Fuer ein einzelnes Wiki im Heimnetz haette das genuegt.

### Entscheidung

Ein nginx-Container nimmt auf Port 80 alle Anfragen entgegen und reicht sie an
`http://wiki:3000` weiter. Die Portfreigabe bei `wiki` wurde entfernt.

### Begruendung

| Grund | Nutzen |
|---|---|
| Standardport | `http://localhost` statt `http://localhost:3000` |
| Ein Eingang | Weitere Anwendungen koennen spaeter dahinter haengen |
| HTTPS | Verschluesselung wird an einer Stelle eingerichtet, nicht je Anwendung |
| Angriffsflaeche | Nur nginx ist von aussen erreichbar, wiki und db nicht mehr |

Der letzte Punkt entspricht dem Umgang mit der Datenbank: erreichbar ist nur,
was erreichbar sein muss.

### Details

**`proxy_pass http://wiki:3000`** nutzt den Service-Namen, keine IP — moeglich,
weil beide Container im selben Compose-Netzwerk liegen (siehe E3).

**Die `proxy_set_header`-Zeilen** reichen die urspruengliche Absenderadresse
durch. Ohne sie sieht Wiki.js als Absender jeder Anfrage nur den
nginx-Container.

**`proxy_http_version 1.1` plus Upgrade/Connection** halten die WebSocket-
Verbindung offen, die Wiki.js fuer die Oberflaeche benutzt.

**Bind Mount statt Named Volume** fuer die Konfiguration
(`./nginx/default.conf:/etc/nginx/conf.d/default.conf:ro`): Die Datei wird im
Editor bearbeitet und liegt im Repository. `:ro` verhindert Schreibzugriff des
Containers.

### Betrieb

Eine geaenderte Konfiguration wirkt nicht von selbst — der Prozess laeuft mit
dem Stand von seinem Start. Erst pruefen, dann neu einlesen:

```bash
docker compose exec nginx nginx -t
docker compose exec nginx nginx -s reload
```

`reload` ist gegenueber `restart` vorzuziehen: laufende Anfragen werden noch
fertig bedient.

---

## E7 — Logischer Dump statt Dateikopie, taeglich per systemd-Timer

**Etappe:** 7 · **Status:** entschieden

### Kontext

Offen seit Etappe 2: Genuegt es, das Volume-Verzeichnis zu kopieren?

Nein. PostgreSQL haelt Aenderungen im Arbeitsspeicher, schreibt in Etappen und
fuehrt ein Protokoll. Eine Dateikopie im laufenden Betrieb erwischt die eine
Datei vor und die andere nach einer Aenderung. Das Ergebnis ist in sich
widerspruechlich — und faellt typischerweise erst beim Zurueckspielen auf.

### Entscheidung

`pg_dump` erzeugt einen **logischen Dump**: reiner SQL-Text, der beschreibt,
wie die Datenbank wiederherzustellen ist. PostgreSQL sorgt dabei selbst fuer
einen in sich stimmigen Stand.

Nebeneffekt: Ein Dump laesst sich auf einer anderen PostgreSQL-Version und auf
einem anderen Betriebssystem einspielen. Eine Dateikopie waere an Version und
System gebunden — relevant fuer den Umzug in Etappe 8.

### Intervall und Aufbewahrung

Zwei getrennte Regler, die oft verwechselt werden:

| | Frage | Wert |
|---|---|---|
| Intervall | Wie viel Arbeit geht im Notfall verloren? | taeglich |
| Aufbewahrung | Wie weit zurueck komme ich? | 14 Tage |

Das ermittelte RPO (maximal hinnehmbarer Datenverlust) liegt bei einer Woche.
Gesichert wird trotzdem taeglich: Ein Dump ist 16 KB gross und in unter einer
Sekunde erzeugt. **Das RPO ist die Anforderung, nicht das Ziel** — wenn
haeufigeres Sichern nichts kostet, sichert man haeufiger.

14 Tage Aufbewahrung decken den zweiten Zweck ab: nicht nur Plattenschaden,
sondern auch "ich habe vor zehn Tagen versehentlich etwas geloescht".

### Automatisierung: systemd-Timer statt cron

| | cron | systemd-Timer |
|---|---|---|
| Aufwand | eine Zeile | zwei Unit-Dateien |
| Rechner war zur Startzeit aus | Lauf faellt aus | wird nachgeholt (`Persistent=true`) |
| Protokoll | keines | `journalctl -u wiki-backup` |

`Persistent=true` gab den Ausschlag: Die VM laeuft nicht rund um die Uhr. Ohne
Nachholen waere praktisch jedes naechtliche Backup ausgefallen.

Aufteilung nach systemd-Logik: `.service` beschreibt **was**, `.timer`
beschreibt **wann**.

### Pruefungen im Skript

Nach dem Dump wird geprueft: Datei nicht leer, Archiv nicht beschaedigt, Inhalt
beginnt wie ein Dump. Schlaegt eine Pruefung fehl, wird die Datei geloescht und
das Skript endet mit Fehler.

Begruendung: **Eine Datei, die es gibt, ist noch kein Backup.** Ein stiller
Fehlschlag, der eine leere Datei hinterlaesst, ist schlimmer als ein lauter.

### Restore

`scripts/restore.sh` mit drei Sicherungen: ohne Argument wird nur aufgelistet,
es fragt nach ausgeschriebenem `ja`, und es sichert vor dem Ueberschreiben den
aktuellen Stand.

Praktisch erprobt: Datenbank mit `DROP DATABASE` geloescht und aus dem Dump
wiederhergestellt. Artikel nach dem Backup-Zeitpunkt waren erwartungsgemaess
verloren — ein Backup ist ein Zeitpunkt, kein Zustand.

### Offen

Die Sicherungen liegen auf derselben virtuellen Festplatte wie die Daten. Das
schuetzt gegen versehentliches Loeschen, nicht gegen Plattenschaden, kaputte VM
oder Diebstahl. Die uebliche Regel lautet **3-2-1**: drei Kopien, zwei Medien,
eine davon an einem anderen Ort. Wird in Etappe 8 aufgegriffen, wenn ohnehin
ein zweiter Rechner ins Spiel kommt.

---

## E8 — HTTPS mit selbst ausgestelltem Zertifikat

**Etappe:** 5a · **Status:** entschieden, mit bekannter Einschraenkung

### Kontext

HTTPS leistet zwei Dinge, die haeufig verwechselt werden:

1. **Verschluesselung** — niemand auf der Strecke kann mitlesen
2. **Identitaet** — der Server weist nach, dass er der ist, der er zu sein
   vorgibt

Punkt 2 setzt voraus, dass eine Stelle, der der Browser bereits vertraut, das
Zertifikat unterschrieben hat.

### Betrachtete Alternativen

| Option | Bewertung |
|---|---|
| Bei HTTP bleiben | Kein Lerninhalt, und die vorhandene `X-Forwarded-Proto`-Zeile bliebe wirkungslos |
| Let's Encrypt | Setzt eine oeffentlich erreichbare Domain voraus. Fuer `localhost` prinzipbedingt nicht moeglich. |
| mkcert (lokale Zertifizierungsstelle) | Keine Browserwarnung, aber verdeckt genau den Unterschied, um den es hier geht |
| **Selbst ausgestelltes Zertifikat** | Verschluesselung funktioniert vollstaendig, Vertrauen fehlt — und macht damit den Unterschied sichtbar |

### Entscheidung

Selbst ausgestelltes Zertifikat, erzeugt von
`scripts/zertifikat-erstellen.sh`. Die Browserwarnung wird bewusst in Kauf
genommen.

Nachgemessen:

```
curl -k https://localhost   ->  HTTP 200, HTTP/2      (verschluesselt)
curl    https://localhost   ->  verweigert            (Ausweis nicht pruefbar)

subject = CN = localhost
issuer  = CN = localhost     <- Aussteller und Inhaber identisch
```

### Details

**`subjectAltName` statt nur `CN`.** Moderne Browser ignorieren den Common Name
und werten ausschliesslich die Subject Alternative Names aus. Ohne diesen
Eintrag waere das Zertifikat auch nach dem Akzeptieren unbrauchbar.

**`-nodes`** laesst den privaten Schluessel unverschluesselt. Andernfalls
muesste bei jedem nginx-Start jemand ein Passwort eintippen — in einem
Container nicht praktikabel.

**Port 80 bleibt offen**, liefert aber keine Inhalte mehr, sondern leitet mit
**302** auf HTTPS um. Bewusst 302 statt 301: eine dauerhafte Umleitung merken
sich Browser hartnaeckig und ueberdauert Korrekturen. Auf einem produktiven
Server waere 301 richtig.

**Nur TLS 1.2 und 1.3** zugelassen; aeltere Versionen gelten als unsicher.

**Der private Schluessel liegt mit Rechten 600 vor** und ist zusammen mit dem
Zertifikat ueber `.gitignore` ausgeschlossen. Auf einer neuen Maschine wird das
Skript erneut aufgerufen statt die Dateien zu kopieren.

**Zwischen nginx und Wiki.js bleibt die Verbindung unverschluesselt.** Das ist
vertretbar, weil diese Strecke das Docker-Netzwerk nicht verlaesst. Wiki.js
erfaehrt ueber `X-Forwarded-Proto` trotzdem, dass der Besucher HTTPS benutzt,
und baut seine Links entsprechend.

### Folge fuer die Inbetriebnahme

Vor dem ersten `docker compose up` muss das Zertifikat erzeugt werden. Fehlt
das Verzeichnis, legt Docker es beim Bind Mount stillschweigend leer an, und
nginx startet in einer Schleife neu. Dokumentiert in der README.
