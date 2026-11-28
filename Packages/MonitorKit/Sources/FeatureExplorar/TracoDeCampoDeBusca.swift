import SwiftUI
import UIKit

/// Põe o traço nativo `searchField` no `UITextField` de um `TextField` do SwiftUI (o contrato pede `searchField`
/// e o SwiftUI ignora `.accessibilityAddTraits(.isSearchField)` em `TextField`: o elemento sai só como campo de texto).
///
/// Vai no `.background` do campo: sobe pelos ancestrais desta view invisível até achar o `UITextField` que ocupa o
/// mesmo lugar e acrescenta o traço. Reaplica a cada layout (o SwiftUI pode recriar o campo).
struct TracoDeCampoDeBusca: UIViewRepresentable {
    func makeUIView(context: Context) -> Marcador { Marcador() }
    func updateUIView(_ view: Marcador, context: Context) { view.setNeedsLayout() }

    final class Marcador: UIView {
        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            isAccessibilityElement = false
            accessibilityElementsHidden = true
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            marcar()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            marcar()
        }

        private func marcar() {
            guard window != nil, let campo = campo() else { return }
            if !campo.accessibilityTraits.contains(.searchField) {
                campo.accessibilityTraits.insert(.searchField)
            }
        }

        /// O `UITextField` mais próximo cujo quadro cruza o deste marcador.
        private func campo() -> UITextField? {
            var ancestral = superview
            for _ in 0..<6 {
                guard let atual = ancestral else { return nil }
                if let achado = Self.campos(em: atual).first(where: { $0.convert($0.bounds, to: self).intersects(bounds) }) {
                    return achado
                }
                ancestral = atual.superview
            }
            return nil
        }

        private static func campos(em view: UIView) -> [UITextField] {
            if let campo = view as? UITextField { return [campo] }
            return view.subviews.flatMap(campos)
        }
    }
}
