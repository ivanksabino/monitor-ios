#!/usr/bin/env bash
# Fase de build do app: copia contracts/fixtures/*.json para Fixtures/ dentro do bundle,
# SÓ na configuração Debug. Em Release nada é copiado (e o FixtureURLProtocol nem compila).
#
# A fonte é a pasta compartilhada com o Android (../contracts/fixtures); nada é duplicado no repo.
# Pode ser sobrescrita com MONITOR_CONTRACTS_DIR (aponta para a pasta contracts/).
set -euo pipefail

DEST="${TARGET_BUILD_DIR:?}/${UNLOCALIZED_RESOURCES_FOLDER_PATH:?}/Fixtures"

if [ "${CONFIGURATION:-}" != "Debug" ]; then
  rm -rf "$DEST"
  echo "copiar-fixtures: configuração ${CONFIGURATION:-?}, fixtures fora do bundle"
  exit 0
fi

CONTRACTS="${MONITOR_CONTRACTS_DIR:-${SRCROOT:?}/../contracts}"
SRC="$CONTRACTS/fixtures"
if [ ! -d "$SRC" ]; then
  echo "error: fixtures não encontradas em $SRC (defina MONITOR_CONTRACTS_DIR)" >&2
  exit 1
fi

rm -rf "$DEST"
mkdir -p "$DEST"
cp "$SRC"/*.json "$DEST"/
echo "copiar-fixtures: $(ls "$DEST" | wc -l | tr -d ' ') arquivos de $SRC"
