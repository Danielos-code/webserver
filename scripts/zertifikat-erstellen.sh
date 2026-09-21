#!/usr/bin/env bash
#
# Erzeugt ein selbst ausgestelltes Zertifikat fuer die lokale Nutzung.
#
# Aufruf:  ./scripts/zertifikat-erstellen.sh
# Ergebnis: nginx/certs/wiki.crt und nginx/certs/wiki.key
#
# Diese Dateien gehoeren NICHT ins Repository — der private Schluessel ist
# ein Geheimnis. Auf einem neuen Rechner wird das Skript einfach erneut
# aufgerufen.

set -euo pipefail

PROJEKT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CERT_DIR="$PROJEKT_DIR/nginx/certs"
GUELTIG_TAGE=365

mkdir -p "$CERT_DIR"

if [ -f "$CERT_DIR/wiki.crt" ]; then
    echo "Es gibt bereits ein Zertifikat:"
    openssl x509 -in "$CERT_DIR/wiki.crt" -noout -subject -enddate
    echo
    read -r -p "Neu erzeugen und das alte ersetzen? Tippe 'ja': " ANTWORT
    [ "$ANTWORT" = "ja" ] || { echo "Abgebrochen."; exit 0; }
fi

echo "Erzeuge Zertifikat fuer localhost, gueltig $GUELTIG_TAGE Tage..."

# -x509   selbst unterschriebenes Zertifikat statt eines Antrags
# -nodes  privaten Schluessel nicht zusaetzlich mit Passwort schuetzen
#         (sonst muesste bei jedem nginx-Start jemand das Passwort eintippen)
# -subj   Angaben zum Inhaber, ohne interaktive Nachfragen
# subjectAltName  fuer welche Namen das Zertifikat gilt. Moderne Browser
#         ignorieren den CN und schauen ausschliesslich hier hinein.
openssl req -x509 -nodes \
    -newkey rsa:2048 \
    -keyout "$CERT_DIR/wiki.key" \
    -out    "$CERT_DIR/wiki.crt" \
    -days   "$GUELTIG_TAGE" \
    -subj   "/CN=localhost" \
    -addext "subjectAltName=DNS:localhost,DNS:ubuntu2404vbox,IP:127.0.0.1" \
    2>/dev/null

# Der private Schluessel geht niemanden sonst etwas an.
chmod 600 "$CERT_DIR/wiki.key"
chmod 644 "$CERT_DIR/wiki.crt"

echo
echo "Fertig:"
openssl x509 -in "$CERT_DIR/wiki.crt" -noout -subject -enddate -ext subjectAltName
echo
ls -l "$CERT_DIR"
