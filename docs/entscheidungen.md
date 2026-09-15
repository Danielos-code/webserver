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
