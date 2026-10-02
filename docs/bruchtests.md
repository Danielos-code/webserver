# Bruchtests

Jede Etappe im [Lernplan](../LERNPLAN.md) hatte einen geplanten Bruchtest:
etwas absichtlich kaputt machen und nachsehen, was wirklich passiert. Diese
Datei zeigt für jede Etappe, ob der Test belegt ist und wo.

Sieben Tests waren bis Etappe 10 nicht schriftlich belegt. Drei davon (1, 2, 5)
waren damals durchgeführt, aber nicht festgehalten worden, einer (5b) war
bewusst übersprungen worden, weil das Ergebnis „offensichtlich“ schien. Alle
sieben wurden am 01. und 02.10.2026 nachgeholt. Die Ausgaben unten stammen aus
diesen Läufen.

Bei drei der sieben kam etwas anderes heraus, als die schlichte Erwartung
vorhersagte (Etappe 0, 2 und 5b). Beim Rückbau von 5b kam außerdem ein Problem
zum Vorschein, das jetzt als [#6](troubleshooting.md) im Troubleshooting-Log
steht. Das ist der Grund, warum hier gemessen und nicht aus dem Gedächtnis
aufgeschrieben wurde.

---

## Übersicht

| Etappe | Bruchtest | Ergebnis in einem Satz | Beleg |
|---|---|---|---|
| 0 | `docker ps` ohne laufenden Docker-Dienst | Nur den Dienst stoppen reicht nicht, der nächste Befehl weckt ihn wieder auf | [unten](#etappe-0--docker-dienst-gestoppt) |
| 1 | Port schon belegt · Datei im Container | Fehler `port is already allocated`, trotzdem bleibt ein Container zurück. Datei überlebt Neustart, aber nicht Löschen | [unten](#etappe-1--port-belegt-datei-im-container) |
| 2 | Datenverlust ohne Volume | Daten sind nicht gelöscht, sondern verwaist | [unten](#etappe-2--datenverlust-ohne-volume) |
| 3 | Wiki.js auf `localhost` zeigen lassen | `ECONNREFUSED` | [E3](entscheidungen.md) |
| 4 | `down` gegen `down -v` | `down -v` löscht das Volume ohne Rückfrage | [unten](#etappe-4--down-gegen-down--v) |
| 5 | Port 3000 direkt aufrufen | Von außen keine Antwort, im Docker-Netz `200` | [unten](#etappe-5--port-3000-direkt) |
| 5a | Browserwarnung trotz Verschlüsselung | Verbindung verschlüsselt, Aussteller = Inhaber | [E8](entscheidungen.md) |
| 5b | Zwischenspeicher auf normale Seiten | Ein Fremder bekam die Seite mit den Administratorrechten des Angemeldeten | [unten](#etappe-5b--zwischenspeicher-auf-angemeldete-seiten) |
| 6 | Passwort committen, löschen, wiederfinden | Mit einem Befehl wiedergefunden. Echte Historie geprüft: sauber | [unten](#etappe-6--passwort-in-der-historie) |
| 7 | Datenbank zerstören, wiederherstellen | `DROP DATABASE`, Restore aus Dump erfolgreich. Der Zusatz „ohne Netz“ ist nicht gesondert festgehalten | [E7](entscheidungen.md) |
| 8 | Zeilenenden und Pfade | `bad interpreter: /bin/bash^M`, Datenbank fehlte | [E11](entscheidungen.md) · [#4](troubleshooting.md) |
| 9 | Container von innen erkunden | Mitglied der Gruppe `docker` = root auf dem Host | [E1](entscheidungen.md) · [E13](entscheidungen.md) · [#5](troubleshooting.md) |

---

## Etappe 0 — Docker-Dienst gestoppt

**Erwartet:** Fehlermeldung bei `docker ps`.
**Tatsächlich:** erst beim zweiten Anlauf.

Docker besteht unter Ubuntu aus zwei Teilen, die systemd getrennt verwaltet:

| Teil | Was er ist |
|---|---|
| `docker.service` | Der eigentliche Docker-Dienst (`dockerd`) |
| `docker.socket` | Nur die „Steckdose“ `/var/run/docker.sock`. systemd hält sie offen und startet `docker.service`, sobald jemand daran anklopft |

Dieses Prinzip heißt *Socket-Aktivierung*: Ein Dienst muss nicht ständig laufen,
er wird beim ersten Kontakt gestartet.

### Nur den Dienst stoppen

```
$ sudo systemctl stop docker.service
Stopping 'docker.service', but its triggering units are still active:
docker.socket

$ docker ps
NAMES               STATUS
webserver-nginx-1   Up Less than a second (health: starting)
webserver-wiki-1    Up Less than a second (health: starting)
webserver-db-1      Up Less than a second (health: starting)
```

systemd warnt sogar. `docker ps` hat Docker wieder aufgeweckt, und der hat
sofort alle drei Container neu gestartet (`restart: unless-stopped`). Ein Befehl
zum *Nachsehen* hat also den ganzen Stack *neu gestartet*.

### Auch die Steckdose stoppen

```
$ sudo systemctl stop docker.socket docker.service
$ docker ps
Cannot connect to the Docker daemon at unix:///var/run/docker.sock. Is the docker daemon running?
```

Das ist die erwartete Meldung. Sie stammt vom Programm `docker`, das selbst nur
ein Bote ist. Die eigentliche Arbeit macht der Dienst hinter dem Socket.

### Wieder anschalten

```
$ sudo systemctl start docker.socket docker.service
$ docker ps
NAMES               STATUS
webserver-nginx-1   Up 43 seconds (healthy)
...
```

Alle drei Container kamen von selbst wieder, Daten unverändert.

**Lehre:** Wer Docker für eine Wartung wirklich anhalten will, muss beide Teile
stoppen. Sonst startet der nächste harmlose Befehl alles wieder.

---

## Etappe 1 — Port belegt, Datei im Container

### Port belegt

Unser nginx hält Port 80. Ein zweiter nginx will ihn auch:

```
$ docker run -d --name bruch-port -p 80:80 nginx:1.27
db855dcd39c8...
docker: Error response from daemon: failed to set up container networking:
driver failed programming external connectivity on endpoint bruch-port (...):
Bind for 0.0.0.0:80 failed: port is already allocated
Rückgabewert: 125

$ docker ps -a --filter name=bruch-port
bruch-port | Created
```

Zuerst gibt Docker die Nummer des neuen Containers aus, dann den Fehler.
Docker **legt den Container also an, bevor** es den Port zu belegen versucht.
Der Container bleibt im Zustand `Created` liegen, und ein zweiter Versuch mit
demselben Namen scheitert dann an `name already in use`, nicht mehr am Port.
Aufräumen mit `docker rm bruch-port`.

### Datei im Container

```
$ docker exec bruch-datei sh -c 'echo hallo > /tmp/notiz.txt'
-- nach docker stop / docker start:
hallo
-- nach docker rm und neuem docker run:
cat: /tmp/notiz.txt: No such file or directory
```

Anhalten und wieder starten ist harmlos, der Container bleibt derselbe. Erst
`rm` wirft ihn weg, und ein neuer `run` erzeugt einen frischen aus dem
unveränderten Image.

---

## Etappe 2 — Datenverlust ohne Volume

**Erwartet:** Container ohne `-v` löschen, Daten sind weg.
**Tatsächlich:** Die Daten sind nicht weg, nur nicht mehr erreichbar.

Ablauf mit einer Wegwerf-Datenbank (nicht der echten `db`):

```
create table notiz ...; insert ... 'ueberlebe ich?'
-- docker rm -f, dann neuer docker run ohne -v:
ERROR:  relation "notiz" does not exist
-- dasselbe mit -v bruch-vol:/var/lib/postgresql:
ueberlebe ich?
```

So weit wie erwartet. Dann die Gegenprobe:

```
$ docker image inspect postgres:18 --format '{{json .Config.Volumes}}'
{"/var/lib/postgresql":{}}

$ docker volume ls -qf dangling=true     (nach Erstellzeit sortiert)
b7ab74aac839...  2026-10-01T14:38:57     <- erster Lauf
b6baa91cb407...  2026-10-01T14:39:01     <- zweiter Lauf
```

Das postgres-Image schreibt selbst vor, dass `/var/lib/postgresql` ein Volume
sein soll. Fehlt `-v`, legt Docker eines ohne Namen an (ein *anonymes Volume*).
Beim Löschen des Containers mit `docker rm` bleibt es liegen, ohne dass ein
Container darauf zeigt (*dangling*, verwaist). Der neue Container bekommt ein
neues, leeres.

Beweis: das verwaiste Volume des ersten Laufs in einen neuen Container
eingehängt:

```
$ docker run ... -v b7ab74aac839...:/var/lib/postgresql postgres:18
$ psql -c "select * from notiz"
ueberlebe ich?
```

**Lehre:** „Ohne Volume sind die Daten weg“ stimmt bei diesem Image nicht. Sie
sind *verloren*, weil sie sich ohne Namen kaum wiederfinden lassen. Das ist für
die Praxis fast genauso schlimm und belegt die Entscheidung für ein benanntes
Volume ([E2](entscheidungen.md)). Nebenwirkung: Verwaiste Volumes sammeln sich
still an. Drei ältere (17., 22. und 28.09.) lagen schon vor diesem Test herum,
vermutlich aus den ersten Etappen.

---

## Etappe 4 — `down` gegen `down -v`

Mit einem eigenen Mini-Projekt (`-p bruchtest`), nicht mit dem echten Stack:

```
== down
 Container bruchtest-db-1 Removed
 Network bruchtest_default Removed
$ docker volume ls --filter name=bruchtest
local     bruchtest_daten           <- Volume noch da
$ ... select * from notiz
noch da

== down -v
 Container bruchtest-db-1 Removed
 Volume bruchtest_daten Removed
 Network bruchtest_default Removed
$ ... select * from notiz
ERROR:  relation "notiz" does not exist
```

`down` räumt Container und Netzwerk weg, die Daten bleiben. `down -v` nimmt das
Volume mit, **ohne Rückfrage**. Im echten Stack wäre das die gesamte
Wiki-Datenbank (siehe Warnung in der [README](../README.md#betrieb)).

---

## Etappe 5 — Port 3000 direkt

```
== vom Host:
curl: (7) Failed to connect to localhost port 3000 after 0 ms: Couldn't connect to server
== aus dem nginx-Container (im Docker-Netz):
200
== über nginx:
200
```

Wiki.js läuft und antwortet, aber nur innerhalb des Docker-Netzes. Von außen
ist Port 3000 nicht etwa gesperrt, er existiert dort gar nicht: Ohne `ports:`
in der Compose-Datei wartet auf dem Host niemand an dieser Tür.

---

## Etappe 5b — Zwischenspeicher auf angemeldete Seiten

**Damals übersprungen**, weil das Ergebnis offensichtlich schien. Nachgeholt,
und es war nicht so offensichtlich wie gedacht.

**Aufbau:** Vorübergehend dieselben Zeilen wie bei `/_assets/` auch in
`location /` eingetragen (Speicher `wiki_assets`, 10 Minuten). Danach wieder
entfernt.

### Vorab: Was sagt Wiki.js selbst?

```
$ curl -sk -D - https://localhost/
HTTP/2 200
vary: Accept-Encoding
```

Keine Anweisung wie `Cache-Control: private` („nur für diesen Betrachter“).
nginx hätte sich daran gehalten. Ohne sie speichert es die Seite klaglos.

### Erster Versuch: alles harmlos?

Angemeldet im Browser neu geladen, danach anonym mit `curl` abgerufen:
`x-cache-status: MISS`, Seite byte-gleich mit der anonymen. Es sah aus, als
würde nichts passieren.

Die eigene Vermutung dazu war: Wiki.js schickt Angemeldeten ein neues
Anmelde-Cookie mit, und solche Antworten speichert nginx nicht. Gemessen mit
einem vorübergehenden Protokolleintrag, der nur „ja/nein“ notiert, nie den
Wert:

```
"GET / HTTP/2.0" cache=MISS set-cookie=nein cache-control=leer angemeldet=ja
"GET / HTTP/2.0" cache=HIT  set-cookie=nein cache-control=leer angemeldet=ja
```

**Vermutung falsch.** Kein Cookie, und die angemeldete Seite *wurde*
gespeichert. Trotzdem bekam `curl` ein `MISS`.

### Die eigentliche Ursache: `Vary`

`vary: Accept-Encoding` heißt: „Speichere mich getrennt, je nachdem welche
Komprimierung der Besucher anbietet.“ Der Browser bietet
`gzip, deflate, br, zstd` an, `curl` ohne Angabe gar nichts. Damit lagen beide
in verschiedenen Fächern. Mit der Angabe eines Browsers:

```
Accept-Encoding: gzip, deflate, br, zstd    x-cache-status: HIT
Accept-Encoding: gzip, deflate, br          x-cache-status: MISS
Accept-Encoding: gzip, deflate              x-cache-status: MISS
```

### Was der Fremde bekam

Die gespeicherte Seite entpackt und mit der anonymen verglichen. Sie
unterscheidet sich in genau einer Angabe, `effective-permissions`. Das sind
die Rechte des Betrachters, als Base64 verpackt (eine Umschrift, keine
Verschlüsselung):

| Recht | anonym | aus dem Speicher, als Fremder erhalten |
|---|---|---|
| Seiten bearbeiten, verwalten, löschen | `false` | **`true`** |
| Versionsgeschichte und Quelltext lesen | `false` | **`true`** |
| System verwalten | `false` | **`true`** |

Ein nicht angemeldeter Besucher bekam eine Seite ausgeliefert, die ihm die
Rechte des Administrators zuschreibt.

**Nicht gemessen:** ob die Oberfläche ihm deshalb Bearbeiten-Knöpfe zeigt, und
ob Wiki.js eine tatsächliche Änderung trotzdem ablehnt. Die eigentlichen
Aktionen laufen über `POST /graphql`, und POST-Anfragen speichert nginx nicht.
Wahrscheinlich prüft der Server dort erneut, belegt ist das hier nicht.

### Lehre

- Das Unglück hängt davon ab, **wer zuerst kommt** und **welche Komprimierung
  der Nächste anbietet**. Ein Test mit `curl` allein hätte Entwarnung gegeben.
  Das macht solche Fehler so tückisch: Sie treten nicht immer auf.
- „Offensichtlich“ war nur das Ergebnis, nicht der Weg dorthin. Zwei eigene
  Vermutungen auf dem Weg waren falsch.
- Die Entscheidung aus [E9](entscheidungen.md), nur `/_assets/` zu speichern,
  ist damit belegt statt begründet.

### Nebenbefund: root darf den Speicher nicht leeren

```
$ docker compose exec nginx sh -c 'rm -rf /var/cache/nginx/wiki/*'
rm: cannot remove '/var/cache/nginx/wiki/0/dc/d36d...': Permission denied
```

Die Dateien gehören dem Benutzer `nginx`, und root fehlt seit Etappe 9 die
Erlaubnis, fremde Dateirechte zu übergehen ([E13](entscheidungen.md)).
Gelöscht wird deshalb als der Benutzer, dem sie gehören:

```bash
docker compose exec -u nginx nginx sh -c 'rm -rf /var/cache/nginx/wiki/*'
```

Ein zweiter Nebenbefund beim Rückbau steht als [#6](troubleshooting.md) im
Troubleshooting-Log.

---

## Etappe 6 — Passwort in der Historie

In einer Wegwerfkopie des Repos, deren Verbindung zu GitHub vorher entfernt
wurde (`git remote remove origin`):

```
$ echo 'DB_PASSWORD=Geheim-Bruchtest-42' > geheim.env
$ git add -f geheim.env && git commit -m "Versehentlich: Passwort committet"
$ git rm geheim.env && git commit -m "Passwort wieder entfernt"

$ ls geheim.env
ls: Zugriff auf 'geheim.env' nicht möglich: Datei oder Verzeichnis nicht gefunden

$ git log -p --all -S 'Geheim-Bruchtest-42'
07c6679 Passwort wieder entfernt
-DB_PASSWORD=Geheim-Bruchtest-42
f858d2a Versehentlich: Passwort committet
+DB_PASSWORD=Geheim-Bruchtest-42

$ git show HEAD~1:geheim.env
DB_PASSWORD=Geheim-Bruchtest-42
```

Die Datei ist weg, das Passwort nicht. Jeder Commit ist ein vollständiger
Schnappschuss, und das Löschen ist nur ein weiterer Schnappschuss obendrauf.
Wer das Repo geklont hat, hat alle davon.

### Gegenprobe am echten Repo

Der Wert aus der echten `.env` in der gesamten Historie gesucht, ohne ihn
anzuzeigen:

```
Fundstellen in der Historie: 0
Commits, die .env, Zertifikate oder backup/ je berührt haben: 0
```
