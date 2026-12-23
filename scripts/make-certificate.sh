#!/bin/bash
# Makes the certificate that every release of Eiland is signed with. You do this once.
#   ./scripts/make-certificate.sh <new folder>
# It is free, and not from Apple: macOS still asks to open the app the first time. But macOS sees by it that the next
# version is the same app, so permissions stay, and Eiland only installs an update that carries it.
# Keep the folder safe and out of the repository. Whoever has it can make updates that every Eiland accepts, and
# without it nobody can.
set -euo pipefail
FOLDER="${1:?Give the folder to put it in}"
[ ! -e "$FOLDER" ] || { echo "$FOLDER exists already. A second certificate would lock out every Eiland that knows the first." >&2; exit 1; }
umask 077
mkdir -p "$FOLDER"
cd "$FOLDER"
cat > request.conf <<P
[req]
distinguished_name = name
x509_extensions = use
prompt = no
[name]
CN = Eiland
[use]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
P
/usr/bin/openssl req -x509 -newkey rsa:3072 -sha256 -nodes -days 7300 -config request.conf -keyout key.pem -out certificate.pem 2>/dev/null
# One line, to paste as the secret EILAND_CERTIFICATE on GitHub.
cat key.pem certificate.pem | base64 | tr -d '\n' > github-secret.txt
echo "Done. Put this in Sources/EilandCore/Update.swift, it is no secret:"
/usr/bin/openssl x509 -in certificate.pem -noout -fingerprint -sha1 | sed 's/.*=//; s/://g'
