#!/usr/bin/env bash
# Self-signed CA + one cert/key per TLS-lab node into <repo>/.tls/ (gitignored; never commit). Idempotent:
# existing files are kept. Each node cert has SAN = IRIS host, gateway host, localhost; usable as server and client.
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
T="$REPO_ROOT/.tls"; mkdir -p "$T"; cd "$T"
if [ ! -f ca.pem ]; then
  cat > ca.cnf <<CNF
[req]
distinguished_name=dn
prompt=no
x509_extensions=v3
[dn]
CN=IMPHC Lab CA
[v3]
basicConstraints=critical,CA:TRUE
keyUsage=critical,keyCertSign,cRLSign
subjectKeyIdentifier=hash
CNF
  openssl req -x509 -newkey rsa:3072 -nodes -keyout ca.key -out ca.pem -days 365 -config ca.cnf
  rm -f ca.cnf
fi
for n in t1 t2 t3; do
  [ -f imphc-$n.pem ] && continue
  cat > $n.cnf <<CNF
[req]
distinguished_name=dn
prompt=no
[dn]
CN=imphc-$n
[ext]
subjectAltName=DNS:imphc-$n,DNS:imphc-$n-gw,DNS:localhost,IP:127.0.0.1
keyUsage=digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth,clientAuth
CNF
  openssl req -new -newkey rsa:3072 -nodes -keyout imphc-$n.key -out $n.csr -config $n.cnf
  openssl x509 -req -in $n.csr -CA ca.pem -CAkey ca.key -CAcreateserial -out imphc-$n.pem -days 365 -extfile $n.cnf -extensions ext
  rm -f $n.csr $n.cnf
done
chmod 644 *.key  # the containers' irisowner/apache must read them (lab only)
echo "certs in $T"
