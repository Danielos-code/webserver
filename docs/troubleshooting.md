# Troubleshooting-Log

Echte Probleme aus dem Aufbau dieses Projekts, mit Diagnoseweg und Lösung.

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
