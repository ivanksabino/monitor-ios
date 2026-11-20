#!/usr/bin/env bash
# Copia Packages/MonitorKit/Package.resolved (versionado, fonte da verdade) para dentro do
# MonitorCidadao.xcodeproj gerado. O build do app resolve pacotes por esse arquivo; sem ele, cada
# `xcodegen generate` em máquina limpa/CI poderia resolver outra 7.x do GRDB.
# Roda sozinho no fim do `xcodegen generate` (options.postGenCommand no project.yml).
#
# Para atualizar o GRDB: `cd Packages/MonitorKit && swift package update`, depois `xcodegen generate`.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ORIGEM="$ROOT/Packages/MonitorKit/Package.resolved"
DESTINO="$ROOT/MonitorCidadao.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"
if [ ! -f "$ORIGEM" ]; then
  echo "error: $ORIGEM não existe (rode 'swift package resolve' em Packages/MonitorKit)" >&2
  exit 1
fi
mkdir -p "$(dirname "$DESTINO")"
cp "$ORIGEM" "$DESTINO"
echo "Package.resolved do app sincronizado com Packages/MonitorKit/Package.resolved"
