#!/usr/bin/env bash
# Client certificates for homeassistant.nelyah.eu (see the Caddyfile).
#
# Usage: nix shell nixpkgs#openssl --command ./ha-client-cert.sh <ca-dir> <device>
#
# <ca-dir> holds the CA private key and must stay outside this repo. The first
# run creates the CA there and copies its public certificate to
# config/ha-clients-ca.pem, which is the only file that belongs in git.
# Every run writes <ca-dir>/<device>.p12, to import in the companion app.
#
# Caddy checks no revocation list. To revoke a device, create a new CA in an
# empty <ca-dir> and reissue the certificates of the devices you keep.
set -euo pipefail

if [[ $# -ne 2 ]]; then
  echo "Usage: $0 <ca-dir> <device>" >&2
  exit 1
fi

repo_ca="$(dirname "$(readlink -f "$0")")/config/ha-clients-ca.pem"
repo_root="$(git -C "$(dirname "$repo_ca")" rev-parse --show-toplevel)"
mkdir -p "$1"
ca_dir="$(readlink -f "$1")"
device="$2"

if [[ "$ca_dir/" == "$repo_root/"* ]]; then
  echo "Refusing: $ca_dir is inside the repo, the CA key must not be committed." >&2
  exit 1
fi
if [[ -e "$ca_dir/$device.p12" ]]; then
  echo "Refusing: $ca_dir/$device.p12 already exists." >&2
  exit 1
fi

umask 077

if [[ ! -e "$ca_dir/ca.key" ]]; then
  openssl ecparam -name prime256v1 -genkey -noout -out "$ca_dir/ca.key"
  openssl req -x509 -new -key "$ca_dir/ca.key" -days 3650 \
    -subj "/CN=homeassistant.nelyah.eu client CA" \
    -addext "basicConstraints=critical,CA:TRUE,pathlen:0" \
    -addext "keyUsage=critical,keyCertSign" \
    -out "$ca_dir/ca.pem"
  echo "Created a new CA in $ca_dir"
fi

if ! cmp --silent "$ca_dir/ca.pem" "$repo_ca"; then
  install -m 644 "$ca_dir/ca.pem" "$repo_ca"
  echo "Updated $repo_ca: commit it and deploy Caddy."
fi

openssl ecparam -name prime256v1 -genkey -noout -out "$ca_dir/$device.key"
openssl req -new -key "$ca_dir/$device.key" -subj "/CN=$device" -out "$ca_dir/$device.csr"
openssl x509 -req -in "$ca_dir/$device.csr" -days 3650 \
  -CA "$ca_dir/ca.pem" -CAkey "$ca_dir/ca.key" -CAcreateserial \
  -extfile <(printf 'basicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=clientAuth\n') \
  -out "$ca_dir/$device.pem"

# Apple's importer rejects OpenSSL 3's default PKCS#12 encryption.
echo "Choose the password the app will ask for when importing the certificate."
openssl pkcs12 -export -name "Home Assistant $device" \
  -inkey "$ca_dir/$device.key" -in "$ca_dir/$device.pem" \
  -certpbe PBE-SHA1-3DES -keypbe PBE-SHA1-3DES -macalg sha1 \
  -out "$ca_dir/$device.p12"

rm "$ca_dir/$device.key" "$ca_dir/$device.csr"
echo "Wrote $ca_dir/$device.p12 (expires $(openssl x509 -in "$ca_dir/$device.pem" -noout -enddate | cut -d= -f2))"
