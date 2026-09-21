#!/usr/bin/env bash
#
# Spielt eine Sicherung der Wiki-Datenbank zurueck.
#
# Aufruf:  ./scripts/restore.sh backup/wiki-2026-09-21_100911.sql.gz
#          ./scripts/restore.sh            (zeigt vorhandene Sicherungen)
#
# ACHTUNG: Der aktuelle Datenbankinhalt wird dabei vollstaendig ersetzt.

set -euo pipefail

PROJEKT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BACKUP_DIR="$PROJEKT_DIR/backup"
cd "$PROJEKT_DIR"

# Ohne Argument: nur auflisten und beenden.
if [ $# -eq 0 ]; then
    echo "Vorhandene Sicherungen:"
    echo
    ls -1t "$BACKUP_DIR"/wiki-*.sql.gz 2>/dev/null | while read -r f; do
        printf '  %-45s %s\n' "$(basename "$f")" "$(du -h "$f" | cut -f1)"
    done
    echo
    echo "Aufruf: $0 <datei>"
    exit 0
fi

DATEI="$1"

if [ ! -f "$DATEI" ]; then
    echo "FEHLER: '$DATEI' gibt es nicht." >&2
    exit 1
fi

if ! gzip -t "$DATEI" 2>/dev/null; then
    echo "FEHLER: '$DATEI' ist beschaedigt." >&2
    exit 1
fi

# Sicherheitsabfrage. Diese Aktion ist nicht rueckgaengig zu machen.
echo "Zurueckspielen: $DATEI"
echo
echo "Der aktuelle Inhalt der Datenbank 'wiki' wird dabei GELOESCHT"
echo "und durch den Stand aus dieser Datei ersetzt."
echo
read -r -p "Wirklich fortfahren? Tippe 'ja': " ANTWORT
if [ "$ANTWORT" != "ja" ]; then
    echo "Abgebrochen. Nichts veraendert."
    exit 0
fi

# Sicherheitsnetz: vor dem Ueberschreiben noch schnell den Ist-Zustand sichern.
echo
echo "Sichere vorsichtshalber den aktuellen Stand..."
"$PROJEKT_DIR/scripts/backup.sh"

echo
echo "Stoppe wiki (sonst laesst sich die Datenbank nicht loeschen)..."
docker compose stop wiki

echo "Loesche und erzeuge die Datenbank neu..."
docker compose exec -T db psql -U postgres -c "DROP DATABASE IF EXISTS wiki;"
docker compose exec -T db psql -U postgres -c "CREATE DATABASE wiki;"

echo "Spiele die Sicherung ein..."
zcat "$DATEI" | docker compose exec -T db psql -U postgres -q wiki

echo "Starte wiki..."
docker compose start wiki

echo
echo "Fertig. Das Wiki braucht ein paar Sekunden, dann ist es unter"
echo "http://localhost wieder erreichbar."
