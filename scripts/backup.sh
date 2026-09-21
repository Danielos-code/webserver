#!/usr/bin/env bash
#
# Sichert die Wiki-Datenbank als SQL-Dump.
#
# Aufruf:  ./scripts/backup.sh
# Ergebnis: backup/wiki-JJJJ-MM-TT_HHMMSS.sql.gz
#
# Aufbewahrung: AUFBEWAHRUNG_TAGE Tage, aeltere werden geloescht.

set -euo pipefail

# -e  bei jedem Fehler sofort abbrechen
# -u  Zugriff auf nicht gesetzte Variablen ist ein Fehler
# -o pipefail  ein Fehler mitten in einer Pipe faellt nicht unter den Tisch
#
# Ohne diese Zeile wuerde das Skript bei einem Fehler munter weiterlaufen und
# am Ende "fertig" melden — der haeufigste Grund fuer Backups, die es gar
# nicht gibt.

PROJEKT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BACKUP_DIR="$PROJEKT_DIR/backup"
AUFBEWAHRUNG_TAGE=14
ZEITSTEMPEL="$(date +%Y-%m-%d_%H%M%S)"
ZIEL="$BACKUP_DIR/wiki-$ZEITSTEMPEL.sql.gz"

cd "$PROJEKT_DIR"
mkdir -p "$BACKUP_DIR"

echo "[$(date '+%F %T')] Backup startet"

# Laeuft die Datenbank ueberhaupt?
if [ "$(docker compose ps -q db)" = "" ]; then
    echo "FEHLER: Container 'db' laeuft nicht. Kein Backup erstellt." >&2
    exit 1
fi

# Dump erzeugen und direkt komprimiert wegschreiben.
# -T verhindert, dass Docker ein Terminal anhaengt und Zeilenenden veraendert.
docker compose exec -T db pg_dump -U postgres wiki | gzip > "$ZIEL"

# Pruefen, ob wirklich etwas Brauchbares herausgekommen ist.
# Eine Datei, die es gibt, ist noch kein Backup.
if [ ! -s "$ZIEL" ]; then
    echo "FEHLER: Datei ist leer, wird geloescht." >&2
    rm -f "$ZIEL"
    exit 1
fi

if ! gzip -t "$ZIEL" 2>/dev/null; then
    echo "FEHLER: Datei ist beschaedigt, wird geloescht." >&2
    rm -f "$ZIEL"
    exit 1
fi

# Hinweis: bewusst "grep -c" statt "head | grep -q". Beide wuerden hier
# frueh aufhoeren zu lesen, zcat bekaeme SIGPIPE und endete mit 141 — was
# "set -o pipefail" als Fehler wertet und eine intakte Sicherung verwerfen
# wuerde. "grep -c" liest die Eingabe vollstaendig.
if ! zcat "$ZIEL" | grep -c "PostgreSQL database dump" >/dev/null; then
    echo "FEHLER: Inhalt sieht nicht nach einem Dump aus, wird geloescht." >&2
    rm -f "$ZIEL"
    exit 1
fi

GROESSE="$(du -h "$ZIEL" | cut -f1)"
echo "[$(date '+%F %T')] Backup fertig: $(basename "$ZIEL") ($GROESSE)"

# Alte Sicherungen aufraeumen
ANZAHL_VORHER="$(find "$BACKUP_DIR" -name 'wiki-*.sql.gz' | wc -l)"
find "$BACKUP_DIR" -name 'wiki-*.sql.gz' -mtime "+$AUFBEWAHRUNG_TAGE" -delete
ANZAHL_NACHHER="$(find "$BACKUP_DIR" -name 'wiki-*.sql.gz' | wc -l)"

if [ "$ANZAHL_VORHER" -ne "$ANZAHL_NACHHER" ]; then
    echo "Aufgeraeumt: $((ANZAHL_VORHER - ANZAHL_NACHHER)) alte Sicherung(en) geloescht."
fi

echo "Vorhandene Sicherungen: $ANZAHL_NACHHER"
