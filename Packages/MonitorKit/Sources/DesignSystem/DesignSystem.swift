// Módulo `DesignSystem`: tokens do Híbrido (claro/escuro), tipografia com Dynamic Type, componentes
// acessíveis (contracts/a11y-nativo.md) e o `PostCard` (casca + blocos).
//
// Reexporta o `ImageLoader` para as features usarem `RemoteImage` sem depender do módulo de imagens
// (Feature ──▶ DesignSystem ──▶ ImageLoader, contracts/arquitetura.md §2).
@_exported import ImageLoader
