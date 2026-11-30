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

/// O rótulo do `MenuBarExtra` vira imagem do item de status e descarta o símbolo do catálogo: rasteriza o símbolo
/// aqui, em `NSImage` template (o macOS tinge conforme o tema da barra).
struct MenuBarHeadphonesIcon: View {
    let isConnected: Bool

    var body: some View {
        Image(nsImage: Self.image(isConnected: isConnected))
    }

    private static func image(isConnected: Bool) -> NSImage {
        let configuration = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
        let base = isConnected
            ? NSImage(named: "lb.headphones.bluetooth")
            : NSImage(systemSymbolName: "headphones", accessibilityDescription: nil)
        let image = base?.withSymbolConfiguration(configuration) ?? NSImage()
        image.isTemplate = true
        return image
    }
}

/// Ícone de alto-falante no `MenuBarExtra` sem fone conectado: rasterizado em `NSImage` template como
/// `MenuBarHeadphonesIcon`, porque o item de status descarta símbolos SF embutidos em `Text`.
struct MenuBarSpeakerIcon: View {
    let volume: Float
    let isMuted: Bool
    var canSetVolume = true

    var body: some View {
        let name = Self.speakerSymbolName(volume: volume, isMuted: isMuted, canSetVolume: canSetVolume)
        Image(nsImage: Self.image(symbolName: name))
    }

    static func speakerSymbolName(volume: Float, isMuted: Bool, canSetVolume: Bool = true) -> String {
        if isMuted { return "speaker.slash" }
        if !canSetVolume { return "speaker.wave.2" }
        if volume.isNaN || volume <= 0 { return "speaker.slash" }
        if volume <= 1.0 / 3.0 { return "speaker.wave.1" }
        if volume <= 2.0 / 3.0 { return "speaker.wave.2" }
        return "speaker.wave.3"
    }

    private static func image(symbolName: String) -> NSImage {
        let configuration = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
        let base = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)
        let image = base?.withSymbolConfiguration(configuration) ?? NSImage()
        image.isTemplate = true
        return image
    }
}
