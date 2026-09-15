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
