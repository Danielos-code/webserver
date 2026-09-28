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
fuer die laufende Shell genuegt `export`.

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

Die fragliche Pruefzeile lautete:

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

`head -5` hat nach fuenf Zeilen genug und schliesst die Leitung. `zcat`
schreibt weiter, findet die Leitung geschlossen vor und wird mit `SIGPIPE`
beendet — Exit-Status 141. Das ist normales, unauffaelliges Verhalten.

`set -o pipefail` wertet jedoch jede Pipe als gescheitert, sobald *irgendein*
Glied ungleich 0 endet. Die Pruefung schlug daher immer fehl, und das Skript
loeschte pflichtbewusst eine einwandfreie Sicherung.

Das Skript hat sich korrekt verhalten: Im Zweifel lieber keine Sicherung als
eine vermeintlich gute.

### Lösung

Ein Werkzeug verwenden, das die Eingabe vollstaendig liest und die Leitung
nicht vorzeitig schliesst:

```bash
if ! zcat "$ZIEL" | grep -c "PostgreSQL database dump" >/dev/null; then
```

`grep -c` zaehlt Treffer und liest dafuer bis zum Ende. Kein SIGPIPE.
(`grep -q` waere dasselbe Problem: es beendet sich beim ersten Treffer.)

### Lehre daraus

`set -o pipefail` ist richtig und sollte in jedem Skript stehen — aber es
aendert die Bedeutung von Pipes, in denen ein Glied absichtlich frueh
aufhoert zu lesen (`head`, `grep -q`, `tail -n`). Exit-Status 141 in einer
Pipe ist fast immer SIGPIPE und kein echter Fehler.

Allgemeiner: Eine Schutzmassnahme kann selbst zur Fehlerquelle werden. Wenn
eine Pruefung fehlschlaegt, ist die erste Frage nicht nur "ist der Inhalt
kaputt?", sondern auch "misst die Pruefung ueberhaupt das, was sie messen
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

Auf der urspruenglichen Maschine lief derselbe Stand einwandfrei.

### Diagnose

`3D000` ist der SQLSTATE-Code von PostgreSQL fuer `invalid_catalog_name`: die
angeforderte Datenbank existiert nicht.

Abgrenzung zu aehnlichen Faellen:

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
urspruenglichen Maschine existierte die Datenbank seitdem einfach weiter, und
es fiel nicht auf, dass sie nicht durch das Repository entsteht.

Ein Lehrbuchfall von "funktioniert auf meinem Rechner": nicht weil die Maschine
besonders waere, sondern weil dort einmal jemand etwas getan hat, das nirgends
festgehalten ist.

### Lösung

Das postgres-Image legt beim ersten Start eine Datenbank an, wenn man ihm den
Namen nennt:

```yaml
  db:
    environment:
      POSTGRES_DB: wiki
```

**Einschraenkung:** Das wirkt ausschliesslich bei einem **leeren** Volume. Ist
die Datenbank bereits initialisiert, wird die Variable ignoriert. Auf einem
Rechner, auf dem der Stack schon einmal lief, muss das Volume geleert oder die
Datenbank von Hand angelegt werden:

```bash
docker compose down -v      # nur, wenn dort keine Daten sind
docker compose up -d
```

### Lehre daraus

Jeder Handgriff, der einmalig beim Einrichten noetig war und nirgends
festgehalten wurde, ist eine Zeitbombe. Er faellt nicht auf, solange dieselbe
Maschine weiterlaeuft — und schlaegt beim Umzug zu, oft Monate spaeter und ohne
erkennbaren Zusammenhang.

Ein zweiter Rechner ist der einzige ehrliche Test dafuer. Er hat kein
Gedaechtnis und keine Nachsicht.

Fehlercodes lohnen sich uebrigens: `3D000` hat die Suche sofort auf "Datenbank
existiert nicht" eingegrenzt, waehrend die Meldung selbst
(`undefined:undefined`) nichts hergab.

---
## #5 — nginx startet immer wieder neu: `cannot load certificate key ... Permission denied`

### Symptom

Nach dem Haerten in Etappe 9 (`cap_drop: ALL` in der Compose-Datei) laufen
Datenbank und Wiki normal, nginx aber nicht:

```
SERVICE   STATUS
db        Up About a minute (healthy)
nginx     Restarting (1) 3 seconds ago      <- startet im Kreis
wiki      Up About a minute (healthy)
```

Verwirrend war: Vorher lief derselbe Container mit **derselben** Konfiguration
und **denselben** Dateien monatelang fehlerfrei. Geaendert wurden nur Rechte.

### Diagnose

Bei einer Neustartschleife steht die Ursache immer direkt vor dem Neustart.
`--tail` zeigt nur das Ende, ohne alle vorherigen Durchlaeufe:

```bash
docker compose logs --tail 15 nginx
```

```
[emerg] 1#1: cannot load certificate key "/etc/nginx/certs/wiki.key":
  ... Permission denied:calling fopen(/etc/nginx/certs/wiki.key, r)
```

`fopen` heisst "Datei oeffnen", `r` steht fuer lesend. Also **kein**
TLS-Problem, sondern ein Rechteproblem: nginx darf die Datei nicht lesen.

Die beiden naechsten Fragen sind damit klar — wem gehoert die Datei, und wer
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
`rw-` fuer den Besitzer, `---` fuer die Gruppe, `---` fuer alle anderen.
**Nur der Besitzer darf lesen und schreiben, sonst niemand.**

Besitzer ist Nummer **1000** (der Benutzer auf dem Host). nginx laeuft als
Nummer **0**. Null ist nicht Tausend — und "alle anderen" duerfen nichts.

**Die Datei war fuer nginx also immer schon gesperrt.** Es ist nur nie
aufgefallen.

### Ursache

Weil Linux die Nummer 0 ("root") die Rechtepruefung des Dateisystems
ueberspringen laesst. Das ist aber **keine Eigenschaft der Null**, sondern eine
einzeln abschaltbare Erlaubnis des Kernels — eine von rund 40, die
*Capabilities* heissen. Diese hier heisst `CAP_DAC_OVERRIDE`.

> DAC steht fuer *Discretionary Access Control* und bezeichnet das klassische
> Rechtemodell mit Besitzer, Gruppe und `rwx`. `DAC_OVERRIDE` heisst also
> woertlich: "darf dieses Modell uebergehen".

`cap_drop: ALL` nimmt alle 40 weg, diese eingeschlossen. Damit steht root vor
der Datei wie jeder andere Benutzer auch.

Dasselbe Muster erklaert auch die drei Fehler, die beim schrittweisen
Zurueckgeben vorher aufgetreten waren. Jede Meldung nennt den abgelehnten
Kernel-Befehl und damit die fehlende Faehigkeit:

| Meldung | Fehlende Faehigkeit |
|---|---|
| `chown("/var/cache/nginx/client_temp", 101) failed` | `CHOWN` — Besitzer aendern |
| `setgid(101) failed` | `SETGID` — Gruppennummer wechseln |
| `setuid(101) failed` | `SETUID` — Benutzernummer wechseln |
| `cannot load certificate key ... Permission denied` | `DAC_READ_SEARCH` — fremde Datei lesen |

### Loesung

Nicht `DAC_OVERRIDE` zurueckgeben, sondern die **schwaechere** Variante
`DAC_READ_SEARCH`. Der Unterschied:

| Faehigkeit | Erlaubt |
|---|---|
| `DAC_OVERRIDE` | fremde Dateien lesen **und schreiben** |
| `DAC_READ_SEARCH` | fremde Dateien nur **lesen** |

nginx muss den Schluessel nur einlesen. Beide Varianten wurden ausprobiert,
beide funktionieren — also die schwaechere nehmen.

```yaml
cap_drop:
  - ALL
cap_add:
  - DAC_READ_SEARCH   # wiki.key hat Rechte 600 und gehoert Nummer 1000
  - CHOWN             # Cache- und Log-Verzeichnis einrichten
  - SETUID            # Arbeitsprozesse herunterstufen
  - SETGID
  - NET_BIND_SERVICE  # Ports 80 und 443, siehe Kommentar in der Compose-Datei
```

Danach startet nginx und liefert HTTPS mit Statuscode 200.

### Die andere moegliche Loesung, und warum nicht

Statt root eine Erlaubnis zurueckzugeben, koennte man **die Datei** aendern:
gehoert sie Nummer 0, genuegen die Rechte 600 ohne jede Ausnahme.

```bash
sudo chown 0:0 nginx/certs/wiki.key
```

Verworfen, weil dann das Erzeugungsskript `sudo` braeuchte und auf jeder neuen
Maschine daran gedacht werden muesste. Genau die Art undokumentierter
Handgriff, die in Etappe 8 zum Problem wurde.

### Lehre daraus

**Root ist kein Schalter, sondern ein Buendel.** Die Nummer 0 bedeutet fuer
sich genommen wenig; die Macht steckt in rund 40 einzelnen Erlaubnissen, die
der Kernel getrennt vergibt. Nimmt man sie weg, bleibt ein root uebrig, der
fast nichts mehr darf.

**Haertung deckt stille Abhaengigkeiten auf.** Dass nginx darauf angewiesen
war, Dateirechte uebergehen zu duerfen, wusste vorher niemand — es hat nur nie
gestoert. Rechte wegzunehmen ist deshalb nicht nur eine
Sicherheitsmassnahme, sondern zeigt ueberhaupt erst, was ein Dienst wirklich
tut.

**Und ein Vorgehen, das sich bewaehrt hat:** erst alles wegnehmen, dann
einzeln zurueckgeben, bis es laeuft. Man muss nichts nachschlagen — die
Fehlermeldung nennt jedes Mal den abgelehnten Kernel-Befehl und damit die
fehlende Faehigkeit.
