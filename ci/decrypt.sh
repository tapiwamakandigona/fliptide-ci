#!/usr/bin/env bash
# All output from this file stays in a temporary private log, never an artifact.
set -euo pipefail
umask 077
ROOT="$PWD"
SECURE="$(mktemp -d "$RUNNER_TEMP/fliptide.XXXXXX")"
export SECURE

stage() { printf '%s\n' "$1" > "$RUNNER_TEMP/fliptide-stage"; }
stage "restore existing signing secrets"
test -n "$UPLOAD_KEYSTORE_B64" && test -n "$KEY_PROPERTIES_B64"
printf '%s' "$UPLOAD_KEYSTORE_B64" | base64 -d > "$SECURE/upload.keystore"
printf '%s' "$KEY_PROPERTIES_B64" | base64 -d > "$SECURE/key.properties"
unset UPLOAD_KEYSTORE_B64 KEY_PROPERTIES_B64
python3 - <<'PY'
import os
from pathlib import Path
root = Path(os.environ["SECURE"])
props = {}
for line in (root/"key.properties").read_text().splitlines():
    if line.strip() and not line.lstrip().startswith(("#", "!")):
        key, value = line.split("=", 1)
        props[key.strip()] = value.strip()
for field, filename in (("storePassword", "store-pass"), ("keyAlias", "alias")):
    value = props[field]
    assert value
    (root/filename).write_text(value)
(root/"key-pass").write_text(props.get("keyPassword") or props["storePassword"])
PY
KEY_ALIAS="$(cat "$SECURE/alias")"
stage "check existing upload key certificate"
keytool -exportcert -keystore "$SECURE/upload.keystore" -storepass:file "$SECURE/store-pass" \
  -alias "$KEY_ALIAS" -file "$SECURE/upload-cert.der"
ACTUAL="$(openssl x509 -inform DER -in "$SECURE/upload-cert.der" -noout -fingerprint -sha256 | cut -d= -f2 | tr -d ':' | tr 'A-F' 'a-f')"
test "$ACTUAL" = "$EXPECTED_CERT_SHA256"
CERT="$(openssl x509 -in ci/upload-cert.pem -noout -fingerprint -sha256 | cut -d= -f2 | tr -d ':' | tr 'A-F' 'a-f')"
test "$CERT" = "$EXPECTED_CERT_SHA256"
stage "verify and decrypt build payload"
python3 ci/payload.py assemble "$SECURE/source.cms"
# Convert either JKS or PKCS12 using the existing secret; no new signing key is generated.
keytool -importkeystore -noprompt -srckeystore "$SECURE/upload.keystore" \
  -srcstorepass:file "$SECURE/store-pass" -srckeypass:file "$SECURE/key-pass" -srcalias "$KEY_ALIAS" \
  -destkeystore "$SECURE/upload.p12" -deststoretype PKCS12 -deststorepass:file "$SECURE/store-pass" \
  -destkeypass:file "$SECURE/store-pass"
openssl pkcs12 -in "$SECURE/upload.p12" -passin file:"$SECURE/store-pass" -nocerts -nodes -out "$SECURE/upload-private.pem"
openssl cms -decrypt -binary -inform DER -in "$SECURE/source.cms" \
  -recip ci/upload-cert.pem -inkey "$SECURE/upload-private.pem" -out "$SECURE/source.zip"
rm -f "$SECURE/upload-private.pem" "$SECURE/upload.p12" "$SECURE/source.cms"
python3 ci/payload.py extract "$SECURE/source.zip" "$SECURE/source"
