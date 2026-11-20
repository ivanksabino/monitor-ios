/// O `APIClient` é a fronteira de rede para o resto do app: quem importa `APIClient` enxerga
/// `HTTPClient`, `Endpoint` e `NetworkError` sem importar `Network` direto.
/// O `Data` depende só do `APIClient` (regra da arquitetura) e traduz `NetworkError → AppError`.
/// Espelho no Android: `:data:api` expõe `:core:network` com `api(project(":core:network"))`.
@_exported import Network
