# Troubleshooting-Log

Echte Probleme aus dem Aufbau dieses Projekts, mit Diagnoseweg und Lösung.

> Hinweis: Hostnamen der genutzten Netzinfrastruktur sind anonymisiert
> (`proxy.firmennetz.intern`, `proxyserver`). Der technische Ablauf ist
> unverändert.

---

## #1 — `docker run` scheitert mit `i/o timeout`, obwohl apt und curl funktionieren

**Etappe:** 0 · **System:** Ubuntu 24.04 in VirtualBox, Netz mit HTTP-Proxy

### Symptom

```
docker: Error response from daemon: failed to resolve reference
"docker.io/library/hello-world:latest": failed to do request:
Head "https://registry-1.docker.io/v2/...": dial tcp 18.205.85.14:443: i/o timeout
```

### Diagnose

Die Fehlermeldung von unten nach oben gelesen: die Ursache ist `dial tcp ...
i/o timeout` — keine Ablehnung, keine Zertifikatsmeldung, sondern gar keine
Antwort. Also ein Netzwerkproblem, kein Docker-Problem.

Widerspruch: `sudo apt update` und `sudo curl https://download.docker.com/...`
hatten kurz zuvor funktioniert.

Prüfung der Proxy-Konfiguration:

| Stelle | Proxy gesetzt? |
|---|---|
| Shell-Umgebung (`env \| grep proxy`) | ja |
| `/etc/environment` | ja |
| `/etc/apt/apt.conf.d/95proxies` | ja |
| `systemctl show docker --property=Environment` | **nein** |

`ping 1.1.1.1` scheiterte ebenfalls — das ist hinter einem HTTP-Proxy jedoch
normal und kein Befund: ICMP kann ein HTTP-Proxy nicht weiterleiten.

### Ursache

`apt` und `curl` sind Kindprozesse der Login-Shell und erben deren
Umgebungsvariablen. `dockerd` wird dagegen von systemd beim Systemstart
gestartet; systemd wertet `/etc/environment` nicht aus (das tut PAM beim Login).
Der Daemon kannte den Proxy daher nicht und versuchte eine Direktverbindung, die
in diesem Netz nicht existiert.

### Lösung

systemd-Drop-in statt Änderung an der Paketdatei:

```bash
sudo mkdir -p /etc/systemd/system/docker.service.d
sudo tee /etc/systemd/system/docker.service.d/http-proxy.conf > /dev/null <<'CONF'
[Service]
Environment="HTTP_PROXY=http://proxy.firmennetz.intern:3128"
Environment="HTTPS_PROXY=http://proxy.firmennetz.intern:3128"
Environment="NO_PROXY=localhost,127.0.0.1,::1,*.local,172.16.0.0/12,192.168.0.0/16"
CONF
sudo systemctl daemon-reload
sudo systemctl restart docker
```

`NO_PROXY` muss die Docker-internen Netzbereiche enthalten, sonst versucht der
Daemon später, Container über den externen Proxy zu erreichen.

### Lehre daraus
Prozesse wie docker oder die aktuelle shell-Session ist immer nur auf dem Stand als sie gestartet wurde. 
Alle Änderungen die man danach gemacht hat, kennt sie nicht, bis man sie aktualisiert bzw neustartet.

---

## #2 — `curl http://localhost:8080` liefert 503 vom Firmenproxy statt der nginx-Seite

**Etappe:** 1 · **System:** Ubuntu 24.04 in VirtualBox, Netz mit HTTP-Proxy

### Symptom

Ein nginx-Container lief nachweislich (`docker ps` zeigte `Up`, Portweiterleitung
`0.0.0.0:8080->80/tcp` war gesetzt). Trotzdem:

```
HTTP/1.1 503 Service Unavailable
Server: squid/3.3.8
X-Squid-Error: ERR_CONNECT_FAIL 111
Via: 1.1 proxyserver (squid/3.3.8)
```

### Diagnose

Entscheidend ist, **wer** geantwortet hat: `Server: squid` und `Via: ... squid`.
Die Antwort kam nicht von nginx, sondern vom Proxy. Nginx hat die Anfrage nie
gesehen.

### Ursache

In der Shell ist `http_proxy=http://proxy.firmennetz.intern:3128` gesetzt, aber kein
`no_proxy`. curl hält sich ausnahmslos daran und schickt *jede* Anfrage an den
Proxy — auch die an `localhost`. Der Proxy hat den Auftrag ausgeführt und auf
**seinem eigenen** `localhost` Port 8080 gesucht. Dort läuft nichts, daher
`ERR_CONNECT_FAIL 111` (Connection refused).

### Lösung

Sofort, zum Nachweis dass nginx lief:

```bash
curl --noproxy '*' -I http://localhost:8080     # -> HTTP/1.1 200 OK, Server: nginx
```

Dauerhaft, in `/etc/environment`:

```
no_proxy="localhost,127.0.0.1,::1,.local"
NO_PROXY="localhost,127.0.0.1,::1,.local"
```

Beide Schreibweisen, weil es keinen Standard gibt und Programme
unterschiedlich nachsehen. Wirksam erst nach erneuter Anmeldung (siehe #1) —
für die laufende Shell genügt `export`.

Firefox nutzt unter Ubuntu die Systemeinstellungen und braucht denselben
Ausnahmeeintrag in den Netzwerkeinstellungen.

### Lehre daraus

`localhost` ist kein Ort, sondern ein relativer Begriff: es bedeutet immer "der,
der gerade fragt". Die Frage ist nie *wo* localhost liegt, sondern **wer** die
Anfrage stellt.

Dasselbe Muster ist in dieser Etappe zweimal aufgetreten — beim Proxy (dessen
localhost der Proxyserver ist) und beim Container (dessen localhost der
Container ist). Bei jedem Verbindungsproblem lohnt daher die Frage: Aus wessen
Sicht ist dieser Name oder diese Adresse gemeint?

---

## #3 — Backup-Skript verwirft eine intakte Sicherung als "kein Dump"

**Etappe:** 7 · **System:** Ubuntu 24.04, bash mit `set -euo pipefail`

### Symptom

Das frisch geschriebene Backup-Skript meldete bei jedem Lauf:

```
FEHLER: Inhalt sieht nicht nach einem Dump aus, wird geloescht.
```

Der erzeugte Dump war dabei nachweislich in Ordnung — von Hand erzeugt und
angesehen, die zweite Zeile lautete `-- PostgreSQL database dump`.

### Diagnose

Die fragliche Prüfzeile lautete:

```bash
if ! zcat "$ZIEL" | head -5 | grep -q "PostgreSQL database dump"; then
```

Exit-Status derselben Pipe, einmal mit und einmal ohne `pipefail`:

```
mit  pipefail:  141
ohne pipefail:    0
```

141 = 128 + 13, also Signal 13: `SIGPIPE`.

### Ursache

`head -5` hat nach fünf Zeilen genug und schließt die Leitung. `zcat`
schreibt weiter, findet die Leitung geschlossen vor und wird mit `SIGPIPE`
beendet — Exit-Status 141. Das ist normales, unauffälliges Verhalten.

`set -o pipefail` wertet jedoch jede Pipe als gescheitert, sobald *irgendein*
Glied ungleich 0 endet. Die Prüfung schlug daher immer fehl, und das Skript
löschte pflichtbewusst eine einwandfreie Sicherung.

Das Skript hat sich korrekt verhalten: Im Zweifel lieber keine Sicherung als
eine vermeintlich gute.

### Lösung

Ein Werkzeug verwenden, das die Eingabe vollständig liest und die Leitung
nicht vorzeitig schließt:

```bash
if ! zcat "$ZIEL" | grep -c "PostgreSQL database dump" >/dev/null; then
```

`grep -c` zählt Treffer und liest dafür bis zum Ende. Kein SIGPIPE.
(`grep -q` wäre dasselbe Problem: es beendet sich beim ersten Treffer.)

### Lehre daraus

`set -o pipefail` ist richtig und sollte in jedem Skript stehen — aber es
ändert die Bedeutung von Pipes, in denen ein Glied absichtlich früh
aufhört zu lesen (`head`, `grep -q`, `tail -n`). Exit-Status 141 in einer
Pipe ist fast immer SIGPIPE und kein echter Fehler.

Allgemeiner: Eine Schutzmaßnahme kann selbst zur Fehlerquelle werden. Wenn
eine Prüfung fehlschlägt, ist die erste Frage nicht nur "ist der Inhalt
kaputt?", sondern auch "misst die Prüfung überhaupt das, was sie messen
soll?".

---

## #4 — Wiki.js startet auf einer neuen Maschine nicht: `Database Connection Error: 3D000`

**Etappe:** 8 · **System:** Windows 11 mit WSL2 und Docker Desktop

### Symptom

Auf dem zweiten Rechner lieferte der Browser `502 Bad Gateway`. Im Log:

```
[MASTER] info: Using database driver pg for postgres [ OK ]
[MASTER] info: Connecting to database...
[MASTER] error: Database Connection Error: 3D000 undefined:undefined
[MASTER] warn: Will retry in 3 seconds... [Attempt 1 of 10]
```

Auf der ursprünglichen Maschine lief derselbe Stand einwandfrei.

### Diagnose

`3D000` ist der SQLSTATE-Code von PostgreSQL für `invalid_catalog_name`: die
angeforderte Datenbank existiert nicht.

Abgrenzung zu ähnlichen Fällen:

| Meldung | Bedeutung |
|---|---|
| `ECONNREFUSED` | Server nicht erreichbar (siehe Etappe 3) |
| `28P01` | Passwort falsch |
| **`3D000`** | **Server erreichbar, Datenbank gibt es nicht** |

Die Verbindung stand also. Nur `DB_NAME: wiki` zeigte ins Leere.

### Ursache

Die Datenbank `wiki` war in Etappe 3 **von Hand** angelegt worden:

```sql
CREATE DATABASE wiki;
```

Dieser Schritt stand weder in der Compose-Datei noch in der README. Auf der
ursprünglichen Maschine existierte die Datenbank seitdem einfach weiter, und
es fiel nicht auf, dass sie nicht durch das Repository entsteht.

Ein Lehrbuchfall von "funktioniert auf meinem Rechner": nicht weil die Maschine
besonders wäre, sondern weil dort einmal jemand etwas getan hat, das nirgends
festgehalten ist.

### Lösung

Das postgres-Image legt beim ersten Start eine Datenbank an, wenn man ihm den
Namen nennt:

```yaml
  db:
    environment:
      POSTGRES_DB: wiki
```

**Einschränkung:** Das wirkt ausschließlich bei einem **leeren** Volume. Ist
die Datenbank bereits initialisiert, wird die Variable ignoriert. Auf einem
Rechner, auf dem der Stack schon einmal lief, muss das Volume geleert oder die
Datenbank von Hand angelegt werden:

```bash
docker compose down -v      # nur, wenn dort keine Daten sind
docker compose up -d
```

### Lehre daraus

Jeder Handgriff, der einmalig beim Einrichten nötig war und nirgends
festgehalten wurde, ist eine Zeitbombe. Er fällt nicht auf, solange dieselbe
Maschine weiterläuft — und schlägt beim Umzug zu, oft Monate später und ohne
erkennbaren Zusammenhang.

Ein zweiter Rechner ist der einzige ehrliche Test dafür. Er hat kein
Gedächtnis und keine Nachsicht.

Fehlercodes lohnen sich übrigens: `3D000` hat die Suche sofort auf "Datenbank
existiert nicht" eingegrenzt, während die Meldung selbst
(`undefined:undefined`) nichts hergab.

---
## #5 — nginx startet immer wieder neu: `cannot load certificate key ... Permission denied`

### Symptom

Nach dem Härten in Etappe 9 (`cap_drop: ALL` in der Compose-Datei) laufen
Datenbank und Wiki normal, nginx aber nicht:

```
SERVICE   STATUS
db        Up About a minute (healthy)
nginx     Restarting (1) 3 seconds ago      <- startet im Kreis
wiki      Up About a minute (healthy)
```

Verwirrend war: Vorher lief derselbe Container mit **derselben** Konfiguration
und **denselben** Dateien monatelang fehlerfrei. Geändert wurden nur Rechte.

### Diagnose

Bei einer Neustartschleife steht die Ursache immer direkt vor dem Neustart.
`--tail` zeigt nur das Ende, ohne alle vorherigen Durchläufe:

```bash
docker compose logs --tail 15 nginx
```

```
[emerg] 1#1: cannot load certificate key "/etc/nginx/certs/wiki.key":
  ... Permission denied:calling fopen(/etc/nginx/certs/wiki.key, r)
```

`fopen` heißt "Datei öffnen", `r` steht für lesend. Also **kein**
TLS-Problem, sondern ein Rechteproblem: nginx darf die Datei nicht lesen.

Die beiden nächsten Fragen sind damit klar — wem gehört die Datei, und wer
will sie lesen?

```bash
$ ls -ln nginx/certs/
-rw-r--r-- 1 1000 1000 1172 wiki.crt
-rw------- 1 1000 1000 1704 wiki.key      <- Rechte 600, Besitzer 1000

$ docker top webserver-nginx-1 -o user,args
root  nginx: master process                <- Leser ist Nummer 0
```

> `ls -ln` statt `ls -l`: Das `n` zeigt die **Nummern** statt der Namen. Genau
> darauf kommt es hier an.

Zum Lesen der Zeile `-rw-------`, auch "600" genannt: Sie besteht aus drei
Dreiergruppen — Rechte des Besitzers, der Gruppe, aller anderen. Hier also
`rw-` für den Besitzer, `---` für die Gruppe, `---` für alle anderen.
**Nur der Besitzer darf lesen und schreiben, sonst niemand.**

Besitzer ist Nummer **1000** (der Benutzer auf dem Host). nginx läuft als
Nummer **0**. Null ist nicht Tausend — und "alle anderen" dürfen nichts.

**Die Datei war für nginx also immer schon gesperrt.** Es ist nur nie
aufgefallen.

### Ursache

Weil Linux die Nummer 0 ("root") die Rechteprüfung des Dateisystems
überspringen lässt. Das ist aber **keine Eigenschaft der Null**, sondern eine
einzeln abschaltbare Erlaubnis des Kernels — eine von rund 40, die
*Capabilities* heißen. Diese hier heißt `CAP_DAC_OVERRIDE`.

> DAC steht für *Discretionary Access Control* und bezeichnet das klassische
> Rechtemodell mit Besitzer, Gruppe und `rwx`. `DAC_OVERRIDE` heißt also
> wörtlich: "darf dieses Modell übergehen".

`cap_drop: ALL` nimmt alle 40 weg, diese eingeschlossen. Damit steht root vor
der Datei wie jeder andere Benutzer auch.

Dasselbe Muster erklärt auch die drei Fehler, die beim schrittweisen
Zurückgeben vorher aufgetreten waren. Jede Meldung nennt den abgelehnten
Kernel-Befehl und damit die fehlende Fähigkeit:

| Meldung | Fehlende Fähigkeit |
|---|---|
| `chown("/var/cache/nginx/client_temp", 101) failed` | `CHOWN` — Besitzer ändern |
| `setgid(101) failed` | `SETGID` — Gruppennummer wechseln |
| `setuid(101) failed` | `SETUID` — Benutzernummer wechseln |
| `cannot load certificate key ... Permission denied` | `DAC_READ_SEARCH` — fremde Datei lesen |

### Lösung

Nicht `DAC_OVERRIDE` zurückgeben, sondern die **schwächere** Variante
`DAC_READ_SEARCH`. Der Unterschied:

| Fähigkeit | Erlaubt |
|---|---|
| `DAC_OVERRIDE` | fremde Dateien lesen **und schreiben** |
| `DAC_READ_SEARCH` | fremde Dateien nur **lesen** |

nginx muss den Schlüssel nur einlesen. Beide Varianten wurden ausprobiert,
beide funktionieren — also die schwächere nehmen.

```yaml
cap_drop:
  - ALL
cap_add:
  - DAC_READ_SEARCH   # wiki.key hat Rechte 600 und gehört Nummer 1000
  - CHOWN             # Cache- und Log-Verzeichnis einrichten
  - SETUID            # Arbeitsprozesse herunterstufen
  - SETGID
  - NET_BIND_SERVICE  # Ports 80 und 443, siehe Kommentar in der Compose-Datei
```

Danach startet nginx und liefert HTTPS mit Statuscode 200.

### Die andere mögliche Lösung, und warum nicht

Statt root eine Erlaubnis zurückzugeben, könnte man **die Datei** ändern:
gehört sie Nummer 0, genügen die Rechte 600 ohne jede Ausnahme.

```bash
sudo chown 0:0 nginx/certs/wiki.key
```

Verworfen, weil dann das Erzeugungsskript `sudo` bräuchte und auf jeder neuen
Maschine daran gedacht werden müsste. Genau die Art undokumentierter
Handgriff, die in Etappe 8 zum Problem wurde.

### Lehre daraus

**Root ist kein Schalter, sondern ein Bündel.** Die Nummer 0 bedeutet für
sich genommen wenig; die Macht steckt in rund 40 einzelnen Erlaubnissen, die
der Kernel getrennt vergibt. Nimmt man sie weg, bleibt ein root übrig, der
fast nichts mehr darf.

**Härtung deckt stille Abhängigkeiten auf.** Dass nginx darauf angewiesen
war, Dateirechte übergehen zu dürfen, wusste vorher niemand — es hat nur nie
gestört. Rechte wegzunehmen ist deshalb nicht nur eine
Sicherheitsmaßnahme, sondern zeigt überhaupt erst, was ein Dienst wirklich
tut.

**Und ein Vorgehen, das sich bewährt hat:** erst alles wegnehmen, dann
einzeln zurückgeben, bis es läuft. Man muss nichts nachschlagen — die
Fehlermeldung nennt jedes Mal den abgelehnten Kernel-Befehl und damit die
fehlende Fähigkeit.

---

## #6 — Konfiguration zurückgesetzt, nginx neu geladen, die alte gilt trotzdem

**Etappe:** 10 (beim Rückbau von Bruchtest 5b) · **System:** Ubuntu 24.04

### Symptom

Eine vorübergehende Änderung an `nginx/default.conf` sollte zurückgenommen
werden:

```bash
git checkout -- nginx/default.conf
docker compose exec nginx nginx -t        # successful
docker compose exec nginx nginx -s reload
```

Auf dem Host war die Datei wieder sauber, `git status` zeigte keine Änderung.
Der laufende nginx enthielt die entfernten Zeilen aber weiterhin:

```
$ docker compose exec nginx nginx -T | grep -c bruch
4
```

### Diagnose

Linux kennt eine Datei nicht unter ihrem Namen, sondern unter einer internen
Nummer (*Inode*). Der Name ist nur ein Wegweiser auf diese Nummer. Vergleich
Host gegen Container:

```
Host:      397260  0 x bruch
Container: 407224  4 x bruch
```

Zwei verschiedene Dateien unter demselben Namen.

### Ursache

`nginx/default.conf` ist als **einzelne Datei** in den Container gereicht
(Bind Mount). Docker hängt dabei beim Start die Datei ein, auf die der Name
gerade zeigt, also eine bestimmte Nummer.

`git checkout` schreibt die alte Fassung nicht in die vorhandene Datei hinein.
Es legt eine neue Datei an und biegt den Namen auf sie um. Der Container hält
weiter die alte Nummer fest und bekommt davon nichts mit. `nginx -s reload`
liest dann gewissenhaft die alte Datei neu ein.

Das Einbauen der Änderung hatte dagegen funktioniert. Es lief über ein kleines
Python-Skript, und das schreibt in die vorhandene Datei hinein. Gemessen in
einer Wegwerfkopie: Ein zweiter Name (harter Link) hält die alte Datei fest,
danach wird verglichen, ob der Name noch auf sie zeigt.

| Werkzeug | Ergebnis |
|---|---|
| `git checkout -- datei` | legt eine **neue** Datei an |
| `sed -i` | legt eine **neue** Datei an |
| Python `open(p, 'w').write(...)` | schreibt in **dieselbe** Datei |

Editoren wurden nicht gemessen. Wer mit einem Editor arbeitet, prüft im
Zweifel selbst mit `stat -c %i datei` vor und nach dem Speichern.

### Lösung

Container neu starten. Dabei wird der Bind Mount neu aufgelöst:

```bash
docker compose restart nginx
docker compose exec nginx nginx -T | grep -c bruch    # 0
```

Dauerhaft vermeiden ließe es sich, indem man das **Verzeichnis** statt der
einzelnen Datei einhängt. Ein Verzeichnis behält seine Nummer, die Dateien
darin dürfen wechseln. Nicht umgesetzt, weil es im Alltag selten auftritt und
`restart` es zuverlässig behebt.

### Lehre daraus

`nginx -t` und `reload` prüfen, was der Container *sieht*, nicht was auf dem
Host liegt. Nach einer Änderung über einen Bind Mount ist die Gegenprobe
`nginx -T` im Container, nicht `cat` auf dem Host.

---

## #7 — Wiki.js zeigt Platzhalter wie `header.search` statt Beschriftungen

**Etappe:** 10 (aufgefallen auf einem Bildschirmfoto für die README) ·
**System:** Ubuntu 24.04 in VirtualBox, Netz mit HTTP-Proxy

### Symptom

Die Oberfläche funktioniert, aber statt Texten stehen interne Schlüssel da:
`header.search`, `sidebar.mainMenu`, `page.toc`, `comments.viewDiscussion`.
Das Protokoll zeigt regelmäßig:

```
[MASTER] info: Syncing locales with Graph endpoint...
[MASTER] error: Syncing locales with Graph endpoint: [ FAILED ]
```

### Diagnose

Was in der Datenbank an Sprachen liegt:

```
 code |  name   | zeichen
------+---------+---------
 en   | English |       2
```

Zwei Zeichen, also ein leeres `{}`. Im Image liegen keine Sprachdateien.
Wiki.js bringt selbst Englisch nicht mit, sondern lädt es von
`graph.requarks.io` nach.

Erreichbarkeit aus dem Container, gemessen mit Node.js im Wiki-Container:

| Weg | Ergebnis |
|---|---|
| direkt | `ETIMEDOUT` |
| über den Proxy (Tunnel per `CONNECT`) | Proxy antwortet `200` |

Der Container kennt keinen Proxy (`docker compose exec wiki env | grep -i proxy`
ist leer). Dasselbe Muster wie bei [#1](#1--docker-run-scheitert-mit-io-timeout-obwohl-apt-und-curl-funktionieren):
Der Host kennt den Proxy, aber ein Prozess, der nicht aus der Login-Shell
stammt, erbt ihn nicht.

### Die naheliegende Lösung reicht nicht

Wiki.js ruft die Sprachen über die Bibliothek `apollo-fetch` ab. Derselbe
Abruf, einmalig im Container ausgeführt:

| Umgebung | Ergebnis |
|---|---|
| nichts gesetzt | `fetch failed` |
| `HTTPS_PROXY` gesetzt | `fetch failed` |
| `HTTPS_PROXY` + `NODE_USE_ENV_PROXY=1` | OK, 70 Sprachen |

Node.js (hier Version 24) beachtet die übliche Variable `HTTPS_PROXY` nicht
von sich aus. Erst mit `NODE_USE_ENV_PROXY=1` schaltet es das ein. Wer nur
`HTTPS_PROXY` setzt, hätte geschlossen, der Proxy sei das Problem gar nicht.

### Lösung

In der `docker-compose.yml` beim Dienst `wiki`:

```yaml
NODE_USE_ENV_PROXY: "1"
HTTPS_PROXY: ${WIKI_PROXY:-}
NO_PROXY: localhost,127.0.0.1,db,nginx
```

Die Proxy-Adresse ist maschinenspezifisch und steht in der `.env`
(`WIKI_PROXY=...`), Vorlage in `.env.example`. Auf einem Rechner ohne Proxy
bleibt sie leer. Gemessen: Ein leerer Wert verhält sich genauso wie gar keine
Angabe, Wiki.js versucht es dann direkt.

`NO_PROXY` sorgt dafür, dass der Healthcheck (`http://localhost:3000/healthz`)
und Verbindungen zu den anderen Diensten nie über den Proxy laufen.

Nach `docker compose up -d wiki`:

```
[MASTER] info: Pulled latest locale updates for English from Graph endpoint: [ COMPLETED ]
[MASTER] info: Syncing locales with Graph endpoint: [ COMPLETED ]

 code | zeichen
------+---------
 en   |   42852
```

### Lehre daraus

Ein Fehler, der nur als Zeile im Protokoll auftaucht, fällt monatelang nicht
auf. Hier fiel er erst auf, als jemand Fremdes das Wiki sehen sollte, auf
einem Bildschirmfoto. Und: Eine Umgebungsvariable zu setzen heißt nicht, dass
das Programm sie auch liest.
