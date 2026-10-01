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

### Nachgewiesen — nachgetragen in Etappe 9

Der Absatz oben war bis dahin eine Einschätzung. Ausgeführt am 29.09.2026 als
`admini`, ohne `sudo`:

```
$ docker run --rm -v /:/host:ro alpine ls /host/home
admini
```

`-v /:/host:ro` hängt das **komplette Wurzelverzeichnis des Hosts** in den
Container, der Prozess darin läuft als Nummer 0 und darf dort lesen. Das `:ro`
war eine freiwillige Selbstbeschränkung auf „nur lesen"; ohne diese zwei
Zeichen wäre der Zugriff schreibend gewesen — auf jede Datei des Systems,
einschließlich derjenigen, die festlegen, wer sich anmelden und wer `sudo`
benutzen darf.

Kein `sudo`, kein Passwort, keine Sicherheitslücke. Nur die Erlaubnis,
überhaupt Container starten zu dürfen.

Am greifbarsten wird es am Zertifikatsschlüssel aus Etappe 5a: `wiki.key` hat
die Rechte 600 und ist damit gegen andere **Benutzer** gut geschützt. Gegen
jemanden, der **Container starten** darf, schützt er gar nichts — der hängt
das Verzeichnis einfach ein.

Damit ist „entspricht praktisch passwortlosem root-Zugriff" keine Einschätzung
mehr, sondern ein Befund.

### Das Muster dahinter

Beim Nachgehen fiel auf, dass zwei scheinbar unverwandte Dinge dieselbe Form
haben:

| Beobachtung | Was wirklich passiert |
|---|---|
| Ein Container darf `/` des Hosts einhängen | Nicht *du* hängst es ein. Du bittest `dockerd`, und der läuft als root |
| Das Wiki lauscht auf Port 80 und 443 | Nicht *du* belegst die Ports. `docker-proxy` tut es, als root |

Nachgemessen, wer die Ports tatsächlich hält:

```
$ ps -eo user,args | grep docker-proxy
root  /usr/bin/docker-proxy -proto tcp -host-ip 0.0.0.0 -host-port 80 ...
root  /usr/bin/docker-proxy -proto tcp -host-ip 0.0.0.0 -host-port 443 ...
```

Und was passiert, wenn man es selbst versucht:

```
Als admini (Nummer 1000), ohne sudo:
  Port 80    -> Permission denied
  Port 443   -> Permission denied
  Port 8080  -> geht
```

Die Ports 1 bis 1023 sind weltweit fest vergeben (80 = Web, 443 = Web
verschlüsselt, 22 = SSH, 25 = Mail). Linux reserviert sie deshalb dem
Systemverwalter: Könnte jeder Benutzer Port 80 belegen, könnte auf einem
Rechner mit mehreren Benutzern irgendwer den Webserver der Maschine spielen.

**Die Sperre war also immer da.** Sie ist nur nie aufgefallen, weil stets ein
root-Dienst dazwischenstand und nicht nachgefragt hat.

Das ist dasselbe Muster wie beim Zertifikatsschlüssel in Etappe 9
(Troubleshooting #5): Die Datei war für nginx immer gesperrt — gemerkt hat man
es erst, als root die Erlaubnis zum Übergehen weggenommen wurde.

### Was Rootless Docker ändern würde — und was es kostet

Bei Rootless läuft nicht mehr `dockerd` als root, sondern als `admini`. Ein
Dienst kann nichts erlauben, was er selbst nicht darf.

Dass im Container trotzdem root sein kann, leistet ein weiterer Namespace —
einer für Benutzernummern. Er rechnet sie um, und wofür, steht auf dieser
Maschine bereits fest:

```
$ cat /etc/subuid
admini:100000:65536      # admini darf die Nummern 100000 bis 165535 benutzen
```

| Im Container | In Wirklichkeit auf dem Host |
|---|---|
| `0` (root) | `1000` (admini) |
| `101` (nginx-Arbeitsprozess) | `100100` |

Der Bruchtest oben liefe danach **weiterhin durch** — der Container-root ist
dann aber tatsächlich `admini`, und dessen eigene Dateien durfte er schon
vorher lesen. Es kommt nichts hinzu. Was wegfiele, ist alles darüber hinaus:
fremde Benutzerverzeichnisse, Systemkonfiguration, Anmeldedaten.

Der Schaden wird also von „das ganze System" auf „das, was der Benutzer
ohnehin konnte" begrenzt.

Der Preis, für diese Maschine konkret:

| | |
|---|---|
| Ports 80 und 443 | Gehen nicht ohne Weiteres — die Sperre gilt auf dem Host, und dort ist man kein root mehr. Entweder `setcap` auf `rootlesskit`, oder die Kernelregel systemweit senken, oder auf 8080/8443 ausweichen und Etappe 5a teilweise zurückdrehen |
| Netzwerk | Läuft über ein Hilfsprogramm im Benutzermodus statt im Kernel, also langsamer |
| Bilderspeicher | Ein eigener, getrennt vom bisherigen — die Images müssten erneut dorthin |

### Entscheidung dazu — Stand Etappe 9

Es bleibt bei der Gruppe `docker`. Rootless löst ein Problem, das diese
Maschine nicht hat: Sie hat genau einen Benutzer, ist eine VM und steht nicht
am Netz.

Der richtige Zeitpunkt ist der eigene Server aus der Kür. Dort ist es keine
Übung, sondern eine echte Entscheidung — und die Voraussetzungen stehen
schon (`/etc/subuid` gesetzt, `dockerd-rootless-setuptool.sh` vorhanden; es
fehlen nur die Pakete `uidmap` und `slirp4netns`).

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

---

## E9 — Zwischenspeicher nur fuer statische Dateien

**Etappe:** 5b · **Status:** entschieden

### Kontext

Nginx kann Antworten zwischenspeichern und sie beim naechsten Mal selbst
ausliefern, ohne das Wiki zu fragen.

Fuer die Wiki-Seiten selbst ist das jedoch gefaehrlich: Ein Cache kennt nur die
angefragte Adresse, nicht den Betrachter. Eine fuer einen angemeldeten Benutzer
erzeugte Seite wuerde beim naechsten Aufruf an einen beliebigen anderen
Besucher ausgeliefert — samt Benutzername und Bearbeiten-Funktionen.

### Vorgehen: erst messen

Die Antwortkopfzeilen zeigen, was Wiki.js selbst erlaubt:

| Adresse | Kopfzeile |
|---|---|
| `/_assets/js/runtime.js` | `cache-control: public, max-age=604800` |
| `/` (eine Seite) | kein `cache-control` |

`public` bedeutet ausdruecklich: darf auch von Zwischenstationen gespeichert
werden. Bei den Seiten fehlt diese Erlaubnis. Die Anwendung beantwortet die
Frage also selbst — geraten werden musste nichts.

### Entscheidung

Zwischengespeichert wird ausschliesslich `location /_assets/`
(CSS, JavaScript, Favicons), 7 Tage, maximal 200 MB.

`location /` bleibt ohne Cache.

### Details

| Einstellung | Zweck |
|---|---|
| `proxy_cache_key "$scheme$request_method$host$request_uri"` | Vollstaendige Adresse als Schluessel, sonst ueberschreiben sich Eintraege |
| `proxy_cache_valid 200 7d` | Nur erfolgreiche Antworten, 7 Tage |
| `proxy_cache_lock on` | Bei gleichzeitigen Anfragen geht nur eine ans Wiki |
| `proxy_cache_use_stale` | Ist das Wiki nicht erreichbar, lieber veraltet als gar nichts |
| `add_header X-Cache-Status $upstream_cache_status` | Macht HIT/MISS von aussen sichtbar |

`proxy_cache_path` steht ausserhalb der server-Bloecke, weil es den Speicher
einmal anlegt; benutzt wird er pro `location`.

### Ergebnis der Messung

20 Anfragen derselben Datei:

| | Gesamt | pro Anfrage |
|---|---|---|
| aus dem Cache | 0,257 s | ~13 ms |
| am Cache vorbei | 0,408 s | ~20 ms |

Rund 37 Prozent schneller — real, aber bescheiden. Gemessen wurde auf
`localhost` ohne Netzwerkstrecke und mit einem einzigen Benutzer. Eingespart
wird nur die Arbeit von Wiki.js.

Spuerbar wird ein Cache erst bei vielen gleichzeitigen Besuchern, bei einer
rechenintensiven Anwendung, oder waehrend eines Neustarts der Anwendung
(dank `proxy_cache_use_stale`).

Hinzu kommt: Der Browser hat einen eigenen Cache und beachtet
`max-age=604800`. Der Nginx-Cache hilft daher vor allem beim **ersten** Besuch
eines Besuchers, nicht bei wiederholten Aufrufen desselben.

### Nebenbefund

Nach dem Test lagen 48 MB in 22 Eintraegen — die Testanfragen mit
Zufallsparameter (`?x=1234`) haben zwanzig Kopien derselben Datei erzeugt. Jede
abweichende Adresse ist ein eigener Eintrag. Ein schlecht gewaehlter
Cache-Schluessel laesst den Speicher schnell volllaufen.

### Lehre

Caching ist kein Schalter, den man umlegt, sondern eine Entscheidung pro
Inhalt. Zwischengespeichert werden darf nur, was **fuer alle gleich** ist und
sich **selten aendert**.

Und: erst messen, dann optimieren. "Cache macht schneller" ist keine brauchbare
Aussage — "37 Prozent, aus diesem Grund, unter diesen Bedingungen" schon.

---

## E10 — Zwei getrennte Installationen, Inhalte wandern per Dump

**Etappe:** 8 · **Status:** entschieden, mit klarem Zielbild

### Kontext

Der Stack laeuft jetzt auf zwei Rechnern: einer Ubuntu-VM und einem
Windows-Laptop mit WSL2. Beide haben eine eigene Datenbank und damit einen
eigenen Inhaltsbestand.

### Betrachtete Alternativen

| Option | Bewertung |
|---|---|
| Eine Installation produktiv, die andere nur zum Testen | Einfach, aber am zweiten Rechner laesst sich nichts nachschlagen |
| **Inhalte per Dump umziehen** | Werkzeuge aus Etappe 7 sind vorhanden, ein Dump ist 16 KB. Manuell, aber verlaesslich. |
| Eine Maschine als Server, die andere greift zu | Setzt voraus, dass die Server-Maschine laeuft und beide im selben Netz sind. Bei Arbeitsrechner und Laptop zu Hause nicht gegeben. |
| Eigener Server (VPS) | Die eigentliche Loesung, aber ein eigenes Vorhaben |

### Entscheidung

Fuer jetzt: zwei getrennte Installationen, Inhalte wandern bei Bedarf als
Dump. Der Weg ist in der README beschrieben.

Als Ziel: ein eigener kleiner Server, von ueberall erreichbar, mit einem
Zertifikat von Let's Encrypt. Damit entfaellt die Frage vollstaendig. In den
Lernplan als Kuer aufgenommen.

### Nebeneffekt

Ein Dump, der auf den zweiten Rechner kopiert wird, liegt auf einer anderen
Festplatte. Damit ist die in E7 als offen vermerkte Luecke zumindest teilweise
geschlossen — die "2" der 3-2-1-Regel (zwei Medien) ist erfuellt, ein wirklich
anderer Ort fehlt weiterhin.

---

## E11 — Portabilitaet: was der zweite Rechner aufgedeckt hat

**Etappe:** 8 · **Status:** behoben

### Kontext

Ziel der Etappe war nicht, das Wiki ein zweites Mal zu betreiben, sondern zu
pruefen, ob sich das Projekt aus dem Repository **reproduzieren** laesst.

### Vorher abgeraeumt

| Problem | Massnahme |
|---|---|
| Git checkt unter Windows mit CRLF aus; Shell-Skripte scheitern dann mit `bad interpreter: /bin/bash^M` | `.gitattributes` erzwingt LF fuer `*.sh`, `*.conf`, `*.yml` |
| Volume war `external` und musste von Hand angelegt werden | Von Compose verwaltet; vorhandene Daten per Dump umgezogen |

### Beim Test gefunden

| Befund | Ursache | Massnahme |
|---|---|---|
| Wiki.js scheitert mit `3D000` | `CREATE DATABASE wiki` war in Etappe 3 von Hand ausgefuehrt und nirgends festgehalten | `POSTGRES_DB: wiki` in der Compose-Datei (Troubleshooting #4) |
| `sudo apt update` in WSL erreicht keine Paketquellen | `sudo` raeumt die Umgebung aus; die vom Windows-Host geerbten Proxy-Variablen fehlen dadurch | Proxy in `/etc/apt/apt.conf.d/95proxies` eintragen, wie auf der VM |

### Erkenntnis

Beide Befunde haben dieselbe Form: ein Handgriff, der einmal beim Einrichten
noetig war und nirgends festgehalten wurde. Auf der urspruenglichen Maschine
faellt so etwas nie auf, weil das Ergebnis dort einfach weiterexistiert.

Ein zweiter Rechner ist der einzige ehrliche Test darauf. Er hat kein
Gedaechtnis und keine Nachsicht.

### Wichtiger Hinweis fuer WSL2

Das Repository gehoert in das **Linux-Dateisystem** von WSL2 (`~/Projekte/...`),
nicht unter `/mnt/c/...`. Dateizugriffe ueber die Windows-Grenze sind langsam
und machen bei Rechten Probleme — dieselbe Begruendung, aus der in E2 Named
Volumes gegenueber Bind Mounts bevorzugt wurden.

---

## E12 — Lebenszeichen: `depends_on` hat nie das zugesichert, was es zu versprechen schien

**Etappe:** 9 · **Status:** entschieden

### Kontext

In der Compose-Datei stand seit Etappe 4 diese Zeile beim Wiki:

```yaml
depends_on:
  - db
```

Das liest sich wie "starte das Wiki erst, wenn die Datenbank bereit ist". Es
bedeutet aber nur: **starte den Datenbank-Container zuerst.**

Dazwischen liegt ein Unterschied, den man leicht uebersieht. Ein Container
gilt fuer Docker als "gestartet", sobald das Programm darin laeuft. Bis
PostgreSQL aber so weit ist, dass es Anfragen entgegennimmt, vergehen noch ein
paar Sekunden — beim allerersten Start deutlich mehr, weil es dann erst seine
Verzeichnisse anlegt.

In dieser Luecke versucht Wiki.js bereits, sich zu verbinden, scheitert
(`ECONNREFUSED`, also "niemand nimmt ab") und beendet sich. Die Zeile
`restart: unless-stopped` startet es daraufhin neu, und beim zweiten oder
dritten Anlauf klappt es.

**Das Ergebnis war richtig, der Weg dorthin war Zufall.** Es ist dieselbe Art
von Problem wie in Etappe 8: etwas funktioniert, aber nicht aus dem Grund, den
man annimmt.

### Entscheidung

Jeder Dienst bekommt einen **Healthcheck** — ein kleines Kommando, das Docker
in festen Abstaenden ausfuehrt, um zu fragen: "arbeitest du?". Antwortet es
mit Erfolg, gilt der Container als `healthy`.

| Dienst | Gepruefte Frage | Kommando |
|---|---|---|
| `db` | Nimmt PostgreSQL Verbindungen an? | `pg_isready -U postgres -d wiki` |
| `wiki` | Antwortet Wiki.js? | `curl -fsS localhost:3000/healthz` |
| `nginx` | Antwortet nginx? | `curl -fsS localhost/healthz` |

Sichtbar wird das Ergebnis in `docker compose ps`:

```
SERVICE   STATUS
db        Up 2 minutes (healthy)
nginx     Up 2 minutes (healthy)
wiki      Up 2 minutes (healthy)
```

Und `depends_on` wird auf die ausfuehrliche Schreibweise umgestellt, die sagt,
*worauf* gewartet werden soll:

```yaml
depends_on:
  db:
    condition: service_healthy    # warte auf den Healthcheck
```

### Warum `pg_isready` und nicht "laeuft der Prozess?"

Weil ein Programm laufen kann, ohne arbeitsfaehig zu sein. PostgreSQL
durchlaeuft nach einem Absturz eine Wiederherstellungsphase: der Prozess ist
da, verbraucht Rechenzeit — und nimmt trotzdem nichts an.

Ein Healthcheck soll die Frage beantworten, auf die es ankommt ("kann ich den
Dienst benutzen?"), nicht die einfachere ("existiert er?").

### Warum nicht ueberall auf `healthy` gewartet wird

| Wartet | Worauf | Warum |
|---|---|---|
| `wiki` auf `db` | `service_healthy` | Wiki.js baut beim Start sofort eine Datenbankverbindung auf. Ohne echte Bereitschaft scheitert es. |
| `nginx` auf `wiki` | `service_started` | nginx muss beim Start nur den *Namen* `wiki` in eine Adresse aufloesen koennen. Dafuer genuegt, dass der Container existiert. |

Die zweite Zeile ist eine bewusste Abwaegung. Mit `service_healthy` wuerde
nginx erst nach gut einer Minute starten und koennte in dieser Zeit nicht
einmal eine Fehlerseite ausliefern. **Strenger ist hier nicht besser.**

### Der Lebenszeichen-Endpunkt in nginx

nginx bringt keinen mit, also wurde einer gebaut — eine Adresse, die schlicht
`ok` zurueckgibt:

```nginx
location = /healthz {
    access_log off;
    return 200 "ok\n";
}
```

Dabei trat ein Problem auf, das erklaert werden muss. Der Block fuer Port 80
enthielt bisher nur eine einzige Anweisung: leite alles auf HTTPS um.

```nginx
server {
    listen 80;
    return 302 https://$host$request_uri;    # galt fuer ALLES
}
```

Diese Umleitung haette auch `/healthz` erwischt — der Healthcheck haette nie
sein `ok` gesehen. Man koennte meinen, ein `location`-Block sei staerker und
gewinne. Ist er aber nicht: nginx arbeitet eine Anfrage in **Phasen** ab, und
ein `return` direkt im `server`-Block laeuft in einer **frueheren Phase** als
die Auswahl des passenden `location`-Blocks. Es kommt also gar nicht mehr
dazu.

Loesung: Die Umleitung wandert selbst in ein `location /`. Damit stehen beide
auf derselben Ebene, und die genauere Angabe gewinnt (`location =` bedeutet
"genau diese Adresse").

Bewusst Port 80 ohne Verschluesselung: Geprueft werden soll, ob nginx
antwortet — nicht, ob das selbst ausgestellte Zertifikat gefaellt. Ein Check
ueber HTTPS muesste die Zertifikatspruefung mit `curl -k` abschalten und
pruefte dann ohnehin weniger.

### Die vier Einstellungen eines Healthchecks

```yaml
healthcheck:
  test: ["CMD-SHELL", "pg_isready -U postgres -d wiki"]
  interval: 10s       # Abstand zwischen zwei Pruefungen
  timeout: 5s         # ab wann eine Pruefung als gescheitert gilt
  retries: 5          # so viele Fehlschlaege in Folge -> "unhealthy"
  start_period: 30s   # Anlaufzeit: Fehlschlaege zaehlen hier NICHT mit
```

`start_period` wird am haeufigsten missverstanden. Es ist **kein** Intervall,
sondern eine Schonfrist beim Start. Ohne sie waere ein langsam startender
Dienst schon `unhealthy`, bevor er ueberhaupt eine Chance hatte.

Gewaehlt: 30 s fuer `db`, 60 s fuer `wiki` (baut beim ersten Start sein
Datenbankschema auf), 10 s fuer `nginx`.

Das Pruefkommando muss **im Image vorhanden sein**. Vorher nachsehen lohnt
sich, sonst steht der Container dauerhaft auf `unhealthy`:

```bash
docker compose exec nginx sh -c 'command -v curl wget nc'
```

Ergebnis hier: `nginx:1.27` hat `curl`, aber weder `wget` noch `nc`.

### Nachgewiesen

Beim Start erscheinen zwei Zeilen, die es vorher nicht gab:

```
Container webserver-db-1    Waiting     <- Compose wartet jetzt wirklich
Container webserver-db-1    Healthy
Container webserver-wiki-1  Starting    <- erst danach
```

Kaltstart des gesamten Stacks: alle drei Dienste nach rund 9 Sekunden gesund.

### Was ein Healthcheck NICHT tut

Er repariert nichts. Docker Compose startet einen Container, der `unhealthy`
wird, **nicht** von selbst neu. Der Zustand wird nur sichtbar gemacht.

Das ist ein wichtiger Unterschied zu `restart: unless-stopped`: Diese Zeile
greift nur, wenn ein Programm tatsaechlich **endet**. Ein Dienst, der laeuft
und trotzdem nichts Sinnvolles tut — haengender Prozess, Endlosschleife —
wird davon gar nicht erfasst. Der Healthcheck erkennt genau diesen Fall, kann
ihn aber nicht beheben.

Automatisch neu starten wuerde erst eine Software, die Container ueberwacht
und steuert (Kubernetes, Docker Swarm).

### Offen

Ein haengender Container wird also erkannt, aber nicht behandelt. Der
naechste Schritt waere eine Ueberwachung, die Alarm schlaegt — sinnvoll erst,
wenn der Stack auf einem Server laeuft, auf den man nicht taeglich schaut
(siehe Kuer im Lernplan).

---

## E13 — Den Containern Rechte wegnehmen

**Etappe:** 9 · **Status:** entschieden

### Vorwissen: Linux kennt keine Benutzernamen

Das ist die Grundlage fuer alles Weitere, deshalb zuerst.

Linux verwaltet Benutzer ueber **Nummern**, nicht ueber Namen. Diese Nummer
heisst **UID** (User ID, also Benutzernummer). Der Name ist nur eine
Beschriftung: Er steht in der Textdatei `/etc/passwd`, damit Menschen nicht
mit Zahlen hantieren muessen.

```
$ id
uid=1000(admini) ...

$ grep -E '^(root|admini):' /etc/passwd
root:x:0:...          <- Nummer 0
admini:x:1000:...     <- Nummer 1000
```

Gehoert eine Datei dem Benutzer `admini`, merkt sich das Dateisystem nicht
"admini", sondern **1000**. Der Name wird erst beim Anzeigen nachgeschlagen.

**Und "root" ist nichts anderes als die Nummer 0.**

### Kontext: Wer laeuft hier eigentlich als wem?

Bestandsaufnahme zu Beginn der Etappe. Dieselben drei Container, zweimal
betrachtet:

```
von innen (docker compose exec)     von aussen (docker top)
nginx  uid=0(root)                  root      nginx: master process
                                    message+  nginx: worker process
wiki   uid=1000(node)               admini    node --no-deprecation server
db     uid=0(root)                  dnsmasq   postgres
```

Die Namen stimmen nicht ueberein, obwohl es dieselben Prozesse sind. Der Grund
folgt direkt aus dem Vorwissen oben: Jeder Container hat eine **eigene
`/etc/passwd`**, also ein eigenes Namensverzeichnis. Die Nummern sind
dieselben, nur die Aufkleber unterscheiden sich:

| Nummer | So nennt sie das Ubuntu | So nennt sie der Container |
|---|---|---|
| 101 | `messagebus` | `nginx` |
| 999 | `dnsmasq` | `postgres` |
| 1000 | `admini` | `node` |

**Die Nummer zaehlt, der Name ist nur ein Aufkleber.**

Die letzte Zeile verdient Aufmerksamkeit: Der Wiki-Prozess laeuft unter
Nummer 1000 — derselben Nummer wie der Benutzer auf dem Host. Fuer den Kernel
sind die beiden nicht zu unterscheiden.

Ein Hinweis zur Messung: `docker compose exec` startet einen **neuen** Prozess,
und zwar als dem Benutzer, den das Image vorgibt. Das kann root sein, obwohl
der eigentliche Dienst laengst heruntergestuft wurde — beim
Datenbank-Container ist genau das der Fall. `docker top` zeigt dagegen die
tatsaechlich laufenden Prozesse.

### Und warum ist das nicht wie bei einer virtuellen Maschine?

Weil eine VM ihren **eigenen Kernel** mitbringt, ein Container aber den des
Wirtsrechners benutzt:

```
Host:      uname -r  ->  7.0.0-31-generic
Container: uname -r  ->  7.0.0-31-generic     (derselbe)
```

Ein Container ist kein kleiner Computer, sondern ein ganz normaler Prozess,
dem die **Sicht** beschnitten wurde. Diese Beschraenkungen heissen
*Namespaces*:

| Was er sieht | Container | Host |
|---|---|---|
| Prozesse | 14 | 290 |
| Rechnername | `1af9f484abdf` | `ubuntu2404vbox` |
| Dateisystem | eigenes Wurzelverzeichnis | das echte |

Getrennt ist die Sicht, nicht die Maschine. Deshalb gilt die Benutzernummer
ueber die Containergrenze hinweg, und deshalb ist die Trennung duenner, als
sie aussieht. Wer dem Docker-Daemon Befehle geben darf, kann sie aufheben
(`-v /:/host`, `--pid=host`, `--privileged`). In E1 ist das nicht nur
beschrieben, sondern ausgefuehrt und belegt.

### Vorwissen: root ist ein Buendel, kein Schalter

Die Nummer 0 ist fuer sich genommen bedeutungslos. Die Macht steckt in rund
40 Einzelerlaubnissen, die der Kernel an sie vergibt. Sie heissen
**Capabilities** (Faehigkeiten) und lassen sich einzeln wegnehmen.

| Faehigkeit | Erlaubt |
|---|---|
| `CHOWN` | aendern, wem eine Datei gehoert |
| `SETUID` / `SETGID` | die eigene Benutzer-/Gruppennummer wechseln |
| `DAC_OVERRIDE` | **Dateirechte ignorieren** — das ist "root darf alles" |
| `DAC_READ_SEARCH` | dasselbe, aber nur lesend |
| `NET_BIND_SERVICE` | Ports unter 1024 belegen |
| `SYS_ADMIN` | Sammelbecken, faktisch wieder volles root |

Nimmt man alle weg, bleibt ein root uebrig, der fast nichts mehr darf.

### Warum ueberhaupt Rechte wegnehmen?

Nicht, weil ein Angriff erwartet wird, sondern um den **Schaden zu begrenzen**,
falls doch einer gelingt. Bricht jemand ueber eine Luecke in Wiki.js ein,
sitzt er in einem Prozess, der nicht einmal mehr den Besitzer einer Datei
aendern kann. Er ist damit nicht harmlos — aber deutlich eingeschraenkter.

### Betrachtete Alternativen fuer nginx

nginx war der einzige Dienst, dessen Hauptprozess als Nummer 0 lief.

| Option | Bewertung |
|---|---|
| So lassen | nginx behaelt alle Standardfaehigkeiten, obwohl es fuenf davon braucht |
| Anderes Image (`nginxinc/nginx-unprivileged`) | Laeuft komplett ohne root. Sauber, aber: lauscht auf anderen Ports, also Konfiguration und Port-Zuordnung aendern — und das Zertifikat muesste fuer eine andere Benutzernummer lesbar gemacht werden. Das Rechteproblem waere nur verschoben. |
| **Faehigkeiten einzeln beschneiden** | Image und Konfiguration bleiben, der Eingriff sind vier Zeilen. Und er zwingt dazu, herauszufinden, was nginx wirklich braucht. |

Warum der nginx-Hauptprozess ueberhaupt root sein muss: Er startet mehrere
Arbeitsprozesse und stuft diese auf einen harmlosen Benutzer herunter
(Nummer 101). Genau dieses Herunterstufen darf nur root.

### Entscheidung

Allen Diensten wird `no-new-privileges` gesetzt. Faehigkeiten werden
weggenommen, wo es geht:

| Dienst | Faehigkeiten | Begruendung |
|---|---|---|
| `wiki` | **alle weg** | Laeuft laut Image ohnehin nicht als root und braucht keine |
| `nginx` | 5 einzeln zurueckgegeben | Hauptprozess muss root sein, siehe oben |
| `db` | **unveraendert** | Siehe unten |

### Wie die fuenf Faehigkeiten ermittelt wurden

Nicht nachgeschlagen, sondern gemessen: **erst alles wegnehmen, dann einzeln
zurueckgeben, bis es laeuft.** Jeder Startversuch nennt genau den Befehl an den
Kernel, der abgelehnt wurde — und damit die fehlende Faehigkeit.

| Stand | Fehler beim Start | Fehlt also |
|---|---|---|
| alles weg | `chown("/var/cache/nginx/client_temp", 101) failed` | `CHOWN` |
| `+ CHOWN` | `setgid(101) failed` | `SETGID` |
| `+ SETGID` | `setuid(101) failed` | `SETUID` |
| `+ SETUID` | startet, liefert HTTP 200 | — |
| im echten Stack | `cannot load certificate key: Permission denied` | `DAC_READ_SEARCH` |

Der letzte Fall ist der lehrreichste und deshalb als
[Troubleshooting #5](troubleshooting.md) ausfuehrlich festgehalten.

Kurzfassung: Der private Schluessel `wiki.key` hat die Rechte **600** — nur
der Besitzer darf lesen. Besitzer ist Nummer 1000. nginx laeuft als Nummer 0,
ist also **nicht** der Besitzer. Dass root solche Dateien sonst trotzdem
liest, ist keine Eigenschaft der Null, sondern die Faehigkeit `DAC_OVERRIDE`.
Die war gerade weggenommen worden.

Zurueckgegeben wurde nicht `DAC_OVERRIDE` (lesen **und** schreiben), sondern
die schwaechere `DAC_READ_SEARCH` (nur lesen). Zum Einlesen des Schluessels
genuegt das; beide Varianten wurden ausprobiert.

### Ergebnis kontrollieren

Der Kernel fuehrt die Faehigkeiten eines Prozesses als eine Zahl, in der jedes
Bit fuer eine Faehigkeit steht. Ablesen und uebersetzen:

```bash
$ docker compose exec nginx grep CapEff /proc/1/status
CapEff: 00000000000004c5

$ capsh --decode=0x4c5
cap_chown, cap_dac_read_search, cap_setgid, cap_setuid, cap_net_bind_service
```

Genau die fuenf, nichts sonst. Bei `wiki` und `db` steht dort `0` — keine
einzige Faehigkeit.

### Ueberraschung: `NET_BIND_SERVICE` wird gar nicht gebraucht

Die bekannte Regel "Ports unter 1024 darf nur root belegen" gilt **im
Container nicht**. Der zustaendige Kernel-Schalter steht dort anders:

```
/proc/sys/net/ipv4/ip_unprivileged_port_start
  Host:      1024
  Container: 0        <- keine Einschraenkung
```

Docker setzt das seit Version 20.10 in jedem Container so. Nachgemessen:
nginx startet auch ohne diese Faehigkeit und liefert HTTP 200.

Sie bleibt trotzdem stehen — aus zwei Gruenden. Erstens ist sie kein Zuviel an
Rechten: Sie ist genau die Faehigkeit, die zum Belegen dieser Ports gehoert.
Zweitens haengt der Stack sonst an einer Docker-Voreinstellung, die andere
Umgebungen (Podman, aeltere Docker-Versionen, eigene Einstellungen) nicht
teilen muessen. Nach Etappe 8 wiegt Portabilitaet schwerer als die letzte
Zeile Sparsamkeit.

### Warum `db` unveraendert bleibt

Der eigentliche PostgreSQL-Prozess laeuft schon als Nummer 999 und hat
`CapEff: 0` — ein Prozess, der nicht root ist, hat ohnehin keine Faehigkeiten.
Da ist nichts mehr wegzunehmen.

Das **Startskript** des Images laeuft aber als root und richtet bei jedem
Start Verzeichnisse und Rechte ein. Mit `cap_drop: ALL` scheitert es:

```
chmod: changing permissions of '/var/run/postgresql': Operation not permitted
chown: changing ownership of '/var/lib/postgresql/18/docker': Operation not permitted
```

Geprueft in beiden Faellen — mit leerem **und** mit bereits eingerichtetem
Datenverzeichnis. Es scheitert jedes Mal sofort, nicht erst auf einer neuen
Maschine. Ein lauter Fehler, keine Zeitbombe.

Man koennte die noetigen Faehigkeiten einzeln zurueckgeben. Das waere am Ende
fast der volle Satz und muesste bei jeder neuen PostgreSQL-Version neu
geprueft werden. Der Gewinn stuende in keinem Verhaeltnis.

`no-new-privileges` kommt trotzdem dazu — das kostet nichts.

### Was `no-new-privileges` tut

Es setzt einen Schalter im Kernel, der besagt: Kein Prozess in diesem
Container kann spaeter mehr Rechte bekommen, als er beim Start hatte.

Das ist noetig, weil Linux einen Mechanismus kennt, mit dem ein Programm
absichtlich mit den Rechten seines Besitzers statt seines Aufrufers laeuft
(`setuid`-Programme — `passwd` ist das klassische Beispiel). Genau ueber
solche Programme laufen viele Rechteausweitungen. Der Schalter macht sie
wirkungslos.

Eine Zeile, kein Nachteil, wirkt gegen eine ganze Klasse von Angriffen. Die
billigste Haertung ueberhaupt.

### Was bewusst nicht gemacht wurde

| Massnahme | Warum nicht |
|---|---|
| `read_only: true` (Dateisystem schreibgeschuetzt) | nginx braucht sein Cache-Verzeichnis beschreibbar, Wiki.js ein Arbeitsverzeichnis. Machbar, aber ein eigener Arbeitsschritt |
| `user:`-Feld setzen | Wuerde dem nginx-Hauptprozess root nehmen, **bevor** er seine Arbeitsprozesse herunterstufen kann. Dafuer gibt es das Unprivileged-Image |
| Images auf eine Pruefsumme festnageln | Siehe unten |

### Woher die Images kommen und warum ihnen vertraut wird

Seit Etappe 4 stehen feste Versionsangaben statt `latest` (`postgres:18`,
`requarks/wiki:2`, `nginx:1.27`). Ein solcher **Tag** ist aber nur ein Zeiger
und kann verschoben werden: `nginx:1.27` zeigt morgen auf den naechsten
Korrekturstand.

Alternativ koennte man auf eine Pruefsumme festnageln
(`nginx:1.27@sha256:...`). Dann laeuft garantiert exakt dasselbe. Bewusst
nicht gemacht: Korrekturstaende enthalten typischerweise
Sicherheitsverbesserungen, die man haben **will**. Eine Pruefsumme macht jede
Aktualisierung zur Handarbeit und die Compose-Datei unleserlich. Fuer ein
Lernprojekt ist der Tag die richtige Abwaegung; wo Auslieferungen exakt
reproduzierbar sein muessen, waere die Antwort umgekehrt.

| Image | Herkunft |
|---|---|
| `nginx`, `postgres` | Docker Official Images — von Docker gepflegt, Bauanleitung oeffentlich einsehbar, automatisch neu gebaut |
| `requarks/wiki` | Vom Hersteller von Wiki.js selbst. Kein offizielles Image, aber die naheliegende Quelle |

Was bleibt: **Vertrauen in den Herausgeber, nicht in den Inhalt.** Geprueft
wurde nichts. Ein Schwachstellenscanner (`docker scout cves <image>` oder
`trivy image <image>`) waere der naechste Schritt.

### Offen

- `read_only: true` mit Ausnahmen fuer die Schreibpfade
- Ein Schwachstellenscan der drei Images — und der Umgang mit dem Ergebnis
- Ein ungesunder Container wird erkannt, aber nicht neu gestartet (siehe E12)
