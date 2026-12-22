#!/usr/bin/env bash
# Fase de build do app: libera HTTP sem TLS para o backend local (chave de Debug `api_base`, D-40),
# SÓ na configuração Debug e só para os três hosts do contrato. O App/Info.plist versionado não tem
# nenhuma exceção de ATS, então Release fica sem ela; aqui só o Info.plist já processado do Debug muda.
set -euo pipefail

PLIST="${TARGET_BUILD_DIR:?}/${INFOPLIST_PATH:?}"

if [ "${CONFIGURATION:-}" != "Debug" ]; then
  # Rede de proteção: se alguém puser a exceção no project.yml, o build de Release falha.
  if /usr/libexec/PlistBuddy -c "Print :NSAppTransportSecurity" "$PLIST" >/dev/null 2>&1; then
    echo "error: Info.plist de ${CONFIGURATION:-?} com NSAppTransportSecurity (exceção de ATS é só do Debug)" >&2
    exit 1
  fi
  echo "ats-debug: configuração ${CONFIGURATION:-?}, sem exceção de ATS"
  exit 0
fi

/usr/libexec/PlistBuddy -c "Delete :NSAppTransportSecurity" "$PLIST" >/dev/null 2>&1 || true
for HOST in localhost 127.0.0.1 10.0.2.2; do
  # O PlistBuddy separa níveis por ":"; os pontos do IP fazem parte da chave.
  /usr/libexec/PlistBuddy -c "Add :NSAppTransportSecurity:NSExceptionDomains:$HOST:NSExceptionAllowsInsecureHTTPLoads bool true" "$PLIST"
done
echo "ats-debug: HTTP liberado para localhost, 127.0.0.1 e 10.0.2.2"
