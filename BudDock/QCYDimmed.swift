import AppKit
import SwiftUI

extension View {
    /// Controle sem leitura do fone fica inativo e esmaecido, no mesmo tom do estado desconectado.
    func dimmed(_ isDimmed: Bool) -> some View {
        disabled(isDimmed).opacity(isDimmed ? 0.55 : 1)
    }
}

/// Fone com o selo de Bluetooth quando conectado, símbolo do sistema quando não. `.font` explícito: sem ele o
/// símbolo `lb.*` não desenha na janela nem no popover (mesma regra do LogiBattery, #77).
struct HeadphonesIcon: View {
    let isConnected: Bool
    let size: CGFloat

    var body: some View {
        if isConnected {
            Image("lb.headphones.bluetooth").font(.system(size: size))
        } else {
            Image(systemName: "headphones").font(.system(size: size))
        }
    }
}

/// Rasteriza o ícone do item de status numa tela de tamanho fixo: o macOS dimensiona o item pela imagem, e
/// glifos de larguras diferentes (alto-falante com ondas, mudo, fone) empurrariam os vizinhos da barra.
enum MenuBarGlyph {
    static let canvas = NSSize(width: 22, height: 18)

    static func image(_ base: NSImage?, slash: Double = 0) -> NSImage {
        let configuration = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
        let glyph = base?.withSymbolConfiguration(configuration)
        let image = NSImage(size: canvas, flipped: false) { rect in
            if let glyph {
                let origin = NSPoint(x: rect.midX - glyph.size.width / 2, y: rect.midY - glyph.size.height / 2)
                glyph.draw(at: origin, from: .zero, operation: .sourceOver, fraction: 1)
            }
            if slash > 0 {
                // Risco do mudo desenhado aos poucos (0...1), como a animação do ícone nativo.
                let from = NSPoint(x: rect.minX + 3, y: rect.maxY - 2)
                let end = NSPoint(x: rect.maxX - 3, y: rect.minY + 2)
                let line = NSBezierPath()
                line.move(to: from)
                line.line(to: NSPoint(x: from.x + (end.x - from.x) * slash, y: from.y + (end.y - from.y) * slash))
                line.lineWidth = 1.6
                line.lineCapStyle = .round
                NSColor.black.setStroke()
                line.stroke()
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

/// O rótulo do `MenuBarExtra` vira imagem do item de status e descarta o símbolo do catálogo: rasteriza o símbolo
/// aqui, em `NSImage` template (o macOS tinge conforme o tema da barra).
struct MenuBarHeadphonesIcon: View {
    let isConnected: Bool
    var slash = 0.0

    var body: some View {
        let base = isConnected
            ? NSImage(named: "lb.headphones.bluetooth")
            : NSImage(systemSymbolName: "headphones", accessibilityDescription: nil)
        Image(nsImage: MenuBarGlyph.image(base, slash: slash))
    }
}

/// Ícone de alto-falante no `MenuBarExtra`: preenchido como o do Som nativo do macOS e com a mesma tela fixa do
/// fone, para o item não mudar de largura entre volume e mudo.
struct MenuBarSpeakerIcon: View {
    let volume: Float
    var canSetVolume = true
    /// Progresso do risco do mudo (0...1); entre os extremos o alto-falante perde as ondas e o risco se desenha.
    var slash = 0.0

    var body: some View {
        let inTransition = slash > 0 && slash < 1
        let name = inTransition
            ? "speaker"
            : Self.speakerSymbolName(volume: volume, isMuted: slash >= 1, canSetVolume: canSetVolume)
        let base = NSImage(systemSymbolName: name + ".fill", accessibilityDescription: nil)
            ?? NSImage(systemSymbolName: name, accessibilityDescription: nil)
        Image(nsImage: MenuBarGlyph.image(base, slash: inTransition ? slash : 0))
    }

    static func speakerSymbolName(volume: Float, isMuted: Bool, canSetVolume: Bool = true) -> String {
        if isMuted { return "speaker.slash" }
        if !canSetVolume { return "speaker.wave.2" }
        if volume.isNaN || volume <= 0 { return "speaker.slash" }
        if volume <= 1.0 / 3.0 { return "speaker.wave.1" }
        if volume <= 2.0 / 3.0 { return "speaker.wave.2" }
        return "speaker.wave.3"
    }
}
