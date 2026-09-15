# Umgebung dieser Maschine — Vorlage

Diese Datei liegt im Repository und beschreibt, **welche** maschinenabhängigen
Werte gebraucht werden. Die echten Werte gehören in `umgebung.local.md`,
die über `.gitignore` ausgeschlossen ist.

## Netz

| Wert | Wofür | Beispiel |
|---|---|---|
| Proxy-Adresse | Docker-Daemon, Shell, apt | `http://proxy.example.intern:3128` |
| `no_proxy` | Damit lokale Aufrufe am Proxy vorbeigehen | `localhost,127.0.0.1,::1,.local` |

In einem Netz ohne Proxy bleiben beide Werte leer; dann entfallen der
systemd-Drop-in und die Einträge in `/etc/environment`.

## Wo die Werte eingetragen werden

- `/etc/systemd/system/docker.service.d/http-proxy.conf` — Docker-Daemon
- `/etc/environment` — Login-Shells
- `/etc/apt/apt.conf.d/95proxies` — apt
