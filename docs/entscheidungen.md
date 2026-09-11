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
