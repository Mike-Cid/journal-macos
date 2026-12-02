import AppKit
import SwiftUI

/// Editor de texto que maqueta y pinta todo su contenido de una vez (TextKit 1).
/// El `TextEditor` de SwiftUI solo pinta lo cercano a la pantalla y el resto aparece al desplazarse.
struct RichTextEditor: NSViewRepresentable {
    @Binding var text: AttributedString
    let baseFont: NSFont
    /// Identificador del bloque que debe recibir el foco; se vacía al dárselo.
    @Binding var focusRequest: UUID?
    let id: UUID
    /// Con la entrada bloqueada el texto se puede seleccionar y copiar, pero no cambiar.
    var isEditable = true
    /// Imagen a un lado: el texto le deja hueco arriba y fluye a su lado.
    var sideImage: SideImage?

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> RichTextView {
        let view = RichTextView(usingTextLayoutManager: false)
        view.delegate = context.coordinator
        view.drawsBackground = false
        view.isRichText = true
        view.importsGraphics = false
        // Deshacer lo lleva `EntryHistory` para toda la entrada, no cada texto por su cuenta.
        view.allowsUndo = false
        view.usesFontPanel = false
        view.isContinuousSpellCheckingEnabled = true
        view.isVerticallyResizable = false
        view.isHorizontallyResizable = false
        view.textContainerInset = .zero
        view.textContainer?.widthTracksTextView = false
        view.layoutManager?.allowsNonContiguousLayout = false
        return view
    }

    func updateNSView(_ view: RichTextView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        view.baseFont = baseFont
        view.isEditable = isEditable
        if coordinator.shownText != text || coordinator.shownFont != baseFont {
            let selection = view.selectedRanges
            view.textStorage?.setAttributedString(RichTextCoding.nsAttributedString(from: text, baseFont: baseFont))
            view.typingAttributes = RichTextCoding.baseAttributes(baseFont)
            view.selectedRanges = selection.filter { NSMaxRange($0.rangeValue) <= (view.textStorage?.length ?? 0) }
            coordinator.shownText = text
            coordinator.shownFont = baseFont
        }
        if let container = view.textContainer, container.containerSize.width.isFinite {
            container.exclusionPaths = exclusionPaths(width: container.containerSize.width)
        }
        if focusRequest == id {
            DispatchQueue.main.async {
                view.window?.makeFirstResponder(view)
                focusRequest = nil
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView view: RichTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0, width.isFinite,
              let container = view.textContainer, let layout = view.layoutManager
        else { return nil }
        container.containerSize = NSSize(width: width, height: .greatestFiniteMagnitude)
        container.exclusionPaths = exclusionPaths(width: width)
        layout.ensureLayout(for: container)
        let height = max(layout.usedRect(for: container).height, layout.defaultLineHeight(for: baseFont), sideImage?.item.height ?? 0)
        return CGSize(width: width, height: ceil(height))
    }

    /// El hueco de la imagen del lado, con su separación, en coordenadas del texto.
    private func exclusionPaths(width: CGFloat) -> [NSBezierPath] {
        guard let sideImage else { return [] }
        let size = CGSize(width: sideImage.item.width + SideImage.gap, height: sideImage.item.height + SideImage.gap / 2)
        let x = sideImage.side == .leading ? 0 : width - size.width
        return [NSBezierPath(rect: CGRect(origin: CGPoint(x: x, y: 0), size: size))]
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: RichTextEditor
        /// Lo que hay ahora mismo en la vista, para no recargarla mientras se escribe.
        var shownText: AttributedString?
        var shownFont: NSFont?

        init(_ parent: RichTextEditor) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? RichTextView, let storage = view.textStorage else { return }
            let text = RichTextCoding.attributedString(from: storage, baseFont: parent.baseFont)
            shownText = text
            parent.text = text
        }
    }
}

/// `NSTextView` con negrita, cursiva y subrayado, y que pega siempre texto sin formato ajeno.
final class RichTextView: NSTextView {
    var baseFont = NSFont.systemFont(ofSize: NSFont.systemFontSize)

    @objc func toggleBold(_ sender: Any?) {
        toggle(.boldFontMask)
    }

    @objc func toggleItalic(_ sender: Any?) {
        toggle(.italicFontMask)
    }

    override func paste(_ sender: Any?) {
        pasteAsPlainText(sender)
    }

    /// Pone o quita un rasgo en la selección; sin selección, en lo que se escriba a continuación.
    private func toggle(_ trait: NSFontTraitMask) {
        let manager = NSFontManager.shared
        func converted(_ font: NSFont, adding: Bool) -> NSFont {
            adding ? manager.convert(font, toHaveTrait: trait) : manager.convert(font, toNotHaveTrait: trait)
        }
        let range = selectedRange()
        guard range.length > 0, let storage = textStorage else {
            let current = typingAttributes[.font] as? NSFont ?? baseFont
            typingAttributes[.font] = converted(current, adding: !manager.traits(of: current).contains(trait))
            return
        }
        guard shouldChangeText(in: range, replacementString: nil) else { return }
        let first = storage.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont ?? baseFont
        let adding = !manager.traits(of: first).contains(trait)
        storage.enumerateAttribute(.font, in: range) { value, subrange, _ in
            storage.addAttribute(.font, value: converted(value as? NSFont ?? baseFont, adding: adding), range: subrange)
        }
        didChangeText()
    }
}

/// Traduce entre el texto guardado (`AttributedString`) y el que edita AppKit.
enum RichTextCoding {
    static func baseAttributes(_ baseFont: NSFont) -> [NSAttributedString.Key: Any] {
        [.font: baseFont, .foregroundColor: NSColor.labelColor]
    }

    static func nsAttributedString(from text: AttributedString, baseFont: NSFont) -> NSAttributedString {
        let manager = NSFontManager.shared
        let result = NSMutableAttributedString()
        for run in text.runs {
            var attributes = baseAttributes(baseFont)
            var font = baseFont
            let intent = run.inlinePresentationIntent ?? []
            // Las entradas antiguas guardaban la negrita como fuente de SwiftUI.
            let legacy = run.font?.resolve(in: EnvironmentValues().fontResolutionContext)
            if intent.contains(.stronglyEmphasized) || legacy?.isBold == true {
                font = manager.convert(font, toHaveTrait: .boldFontMask)
            }
            if intent.contains(.emphasized) || legacy?.isItalic == true {
                font = manager.convert(font, toHaveTrait: .italicFontMask)
            }
            attributes[.font] = font
            if run.underlineStyle != nil { attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue }
            if run.strikethroughStyle != nil { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            result.append(NSAttributedString(string: String(text[run.range].characters), attributes: attributes))
        }
        return result
    }

    /// Solo se guarda lo que el usuario puede cambiar: negrita, cursiva, subrayado y tachado
    /// respecto a la fuente base del bloque.
    static func attributedString(from storage: NSAttributedString, baseFont: NSFont) -> AttributedString {
        let manager = NSFontManager.shared
        let baseTraits = manager.traits(of: baseFont)
        var result = AttributedString()
        storage.enumerateAttributes(in: NSRange(location: 0, length: storage.length)) { attributes, range, _ in
            var piece = AttributedString(storage.attributedSubstring(from: range).string)
            let traits = manager.traits(of: attributes[.font] as? NSFont ?? baseFont).subtracting(baseTraits)
            var intent: InlinePresentationIntent = []
            if traits.contains(.boldFontMask) { intent.insert(.stronglyEmphasized) }
            if traits.contains(.italicFontMask) { intent.insert(.emphasized) }
            if !intent.isEmpty { piece.inlinePresentationIntent = intent }
            if (attributes[.underlineStyle] as? Int ?? 0) != 0 { piece.underlineStyle = .single }
            if (attributes[.strikethroughStyle] as? Int ?? 0) != 0 { piece.strikethroughStyle = .single }
            result.append(piece)
        }
        return result
    }
}
