#!/usr/bin/env python3
"""Verifica as regras de dependência da arquitetura (contracts/arquitetura.md §2) no MonitorKit.

O Xcode compila todos os targets do pacote na mesma pasta de produtos, então um `import` de um
módulo NÃO declarado em Package.swift ainda compila (ex.: FeaturePerfil importando FeatureFeed).
Este script fecha essa brecha e roda como fase de build do app (e sozinho, na linha de comando):

1. Package.swift respeita as regras (Feature não depende de Feature/Data; core não conhece o domínio...).
2. Cada `import` de um módulo do pacote, em Sources/<Target>, está entre as dependências declaradas do target.

Uso: scripts/verificar-dependencias.py   (código de saída 1 se houver violação)
"""
import json
import os
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
PACKAGE = ROOT / "Packages" / "MonitorKit"

CORE_SEM_DOMINIO = {"Network", "ImageLoader", "Storage", "Database", "Analytics", "FeatureFlags"}

# Dependências permitidas por target (o conjunto máximo; Package.swift pode declarar menos).
PERMITIDAS = {
    "Network": set(),
    "ImageLoader": {"Network"},
    "Storage": set(),
    "Database": {"GRDB"},
    "Analytics": set(),
    "FeatureFlags": set(),
    "Domain": set(),
    "APIClient": {"Network"},
    # Data fala com a rede só pelo APIClient, que reexporta o Network (`@_exported import Network`):
    # `import Network` direto no Data continua proibido.
    "Data": {"Domain", "APIClient", "Database"},
    "DesignSystem": {"ImageLoader"},
    "Routing": {"Domain"},
    "TestSupport": {"Network", "Analytics", "Storage", "FeatureFlags", "Domain", "Routing", "Database"},
}
# Analytics e FeatureFlags: as features registram eventos e leem flags pelas fachadas/protocolos;
# o App escolhe sinks e provedores concretos.
FEATURE_PERMITIDAS = {"Domain", "DesignSystem", "Routing", "Analytics", "FeatureFlags"}


def dump_package():
    # Ambiente limpo: dentro do build do Xcode, SDKROOT/ARCHS do iOS confundem o `swift package`.
    env = {k: os.environ[k] for k in ("PATH", "HOME", "DEVELOPER_DIR", "TMPDIR") if k in os.environ}
    result = subprocess.run(
        ["xcrun", "swift", "package", "--package-path", str(PACKAGE), "dump-package"],
        capture_output=True, text=True, env=env,
    )
    if result.returncode != 0:
        print(f"error: verificar-dependencias: `swift package dump-package` falhou:\n{result.stderr}")
        sys.exit(1)
    return json.loads(result.stdout)


def nome_da_dependencia(dep):
    if "byName" in dep:
        return dep["byName"][0]
    if "target" in dep:
        return dep["target"][0]
    if "product" in dep:
        return dep["product"][0]
    raise ValueError(f"dependência desconhecida: {dep}")


def main():
    package = dump_package()
    alvos = {t["name"]: t for t in package["targets"]}
    modulos_do_pacote = {n for n, t in alvos.items() if t["type"] != "test"}
    erros = []

    for nome, alvo in alvos.items():
        if alvo["type"] == "test":
            continue
        declaradas = {nome_da_dependencia(d) for d in alvo.get("dependencies", [])}

        permitidas = FEATURE_PERMITIDAS if nome.startswith("Feature") and nome != "FeatureFlags" else PERMITIDAS.get(nome)
        if permitidas is None:
            erros.append(f"{nome}: target sem regra na arquitetura (atualize scripts/verificar-dependencias.py)")
        else:
            for dep in sorted(declaradas - permitidas):
                erros.append(f"Package.swift: {nome} → {dep} viola a arquitetura (permitido: {sorted(permitidas) or 'nada'})")

        pasta = PACKAGE / "Sources" / nome
        for arquivo in sorted(pasta.rglob("*.swift")):
            for numero, linha in enumerate(arquivo.read_text(encoding="utf-8").splitlines(), start=1):
                m = re.match(r"\s*(?:@testable\s+|@_exported\s+|@preconcurrency\s+)*import\s+(?:(?:struct|class|enum|protocol|func|var|typealias)\s+)?(\w+)", linha)
                if not m:
                    continue
                modulo = m.group(1)
                if modulo in modulos_do_pacote and modulo != nome and modulo not in declaradas:
                    relativo = arquivo.relative_to(ROOT)
                    erros.append(f"{relativo}:{numero}: error: {nome} importa {modulo}, que não está nas dependências declaradas")

    for nome in CORE_SEM_DOMINIO:
        deps = {nome_da_dependencia(d) for d in alvos[nome].get("dependencies", [])}
        if "Domain" in deps:
            erros.append(f"Package.swift: {nome} não pode conhecer o Domain")

    if erros:
        for erro in erros:
            print(erro if "error:" in erro else f"error: {erro}")
        return 1
    print(f"verificar-dependencias: {len(modulos_do_pacote)} módulos ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())
