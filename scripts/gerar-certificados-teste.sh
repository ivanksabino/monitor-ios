#!/usr/bin/env bash
# Gera os certificados de TESTE usados pelos testes de pinning e mTLS do módulo Network.
# Nada aqui vale fora dos testes: CA própria, hosts .test, chaves sem proteção.
#
# Uso: scripts/gerar-certificados-teste.sh
# Saída: Packages/MonitorKit/Tests/NetworkTests/Certificados/
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/Packages/MonitorKit/Tests/NetworkTests/Certificados"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$OUT"
cd "$WORK"

HOST="api.monitorcidadao.test"
P12_PASSWORD="teste-monitor"

spki_sha256() { # $1 = certificado PEM
  openssl x509 -in "$1" -pubkey -noout | openssl pkey -pubin -outform der | openssl dgst -sha256 -binary | base64
}

# CA de teste (RSA 2048)
openssl req -x509 -newkey rsa:2048 -nodes -keyout ca.key -out ca.pem -days 7300 -sha256 \
  -subj "/CN=Monitor Cidadao Teste CA" \
  -addext "basicConstraints=critical,CA:TRUE" -addext "keyUsage=critical,keyCertSign,cRLSign" 2>/dev/null

leaf() { # $1 = nome, $2 = tipo de chave (rsa|ec)
  if [ "$2" = "ec" ]; then
    openssl ecparam -name prime256v1 -genkey -noout -out "$1.key"
  else
    openssl genrsa -out "$1.key" 2048 2>/dev/null
  fi
  openssl req -new -key "$1.key" -out "$1.csr" -subj "/CN=$HOST"
  cat > "$1.ext" <<EOF
basicConstraints=critical,CA:FALSE
keyUsage=critical,digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectAltName=DNS:$HOST
EOF
  openssl x509 -req -in "$1.csr" -CA ca.pem -CAkey ca.key -CAcreateserial -out "$1.pem" -days 365 -sha256 -extfile "$1.ext" 2>/dev/null
}

leaf servidor-rsa rsa
leaf servidor-ec ec

# CA intermediária só do cliente (cenário comum: o certificado de cliente NÃO é emitido direto pela raiz,
# então a cadeia intermediária precisa ir junto no handshake mTLS).
openssl genrsa -out intermediaria-cliente.key 2048 2>/dev/null
openssl req -new -key intermediaria-cliente.key -out intermediaria-cliente.csr -subj "/CN=Monitor Cidadao Teste Cliente CA"
printf "basicConstraints=critical,CA:TRUE,pathlen:0\nkeyUsage=critical,keyCertSign,cRLSign\n" > intermediaria-cliente.ext
openssl x509 -req -in intermediaria-cliente.csr -CA ca.pem -CAkey ca.key -CAcreateserial -out intermediaria-cliente.pem \
  -days 3650 -sha256 -extfile intermediaria-cliente.ext 2>/dev/null

# Identidade de cliente para mTLS (RSA), emitida pela intermediária e empacotada em PKCS#12 com a cadeia
# (intermediária + raiz), com algoritmos que o iOS importa.
openssl genrsa -out cliente.key 2048 2>/dev/null
openssl req -new -key cliente.key -out cliente.csr -subj "/CN=monitor-cliente-teste"
printf "basicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=clientAuth\n" > cliente.ext
openssl x509 -req -in cliente.csr -CA intermediaria-cliente.pem -CAkey intermediaria-cliente.key -CAcreateserial \
  -out cliente.pem -days 365 -sha256 -extfile cliente.ext 2>/dev/null
cat intermediaria-cliente.pem ca.pem > cadeia-cliente.pem
openssl pkcs12 -export -inkey cliente.key -in cliente.pem -certfile cadeia-cliente.pem -name "monitor-cliente-teste" \
  -passout "pass:$P12_PASSWORD" -keypbe AES-256-CBC -certpbe AES-256-CBC -macalg sha256 -out cliente.p12

for name in ca servidor-rsa servidor-ec intermediaria-cliente cliente; do
  openssl x509 -in "$name.pem" -outform der -out "$OUT/$name.der"
done
cp cliente.p12 "$OUT/cliente.p12"

# Data de verificação fixa (1 dia após a emissão) para o teste não vencer com o tempo.
NOT_BEFORE="$(openssl x509 -in servidor-rsa.pem -noout -startdate | cut -d= -f2)"
VERIFY_EPOCH=$(( $(date -j -f "%b %e %H:%M:%S %Y %Z" "$NOT_BEFORE" +%s) + 86400 ))

cat > "$OUT/certificados.json" <<EOF
{
  "host": "$HOST",
  "senha_p12": "$P12_PASSWORD",
  "verificar_em_epoch": $VERIFY_EPOCH,
  "spki_sha256": {
    "ca": "$(spki_sha256 ca.pem)",
    "servidor-rsa": "$(spki_sha256 servidor-rsa.pem)",
    "servidor-ec": "$(spki_sha256 servidor-ec.pem)",
    "intermediaria-cliente": "$(spki_sha256 intermediaria-cliente.pem)",
    "cliente": "$(spki_sha256 cliente.pem)"
  }
}
EOF
echo "Certificados de teste gerados em $OUT"
