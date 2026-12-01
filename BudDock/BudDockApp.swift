import AppIntents
import AppKit
import QCYKit
import SwiftUI

/// App BudDock: janela principal (T12), item na barra de menu como hub de som (T13/T21) e ajustes (Cmd+,).
@main
struct BudDockApp: App {
    @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate
    @Environment(\.openWindow) private var openWindow

    init() {
        // Antes de qualquer `shared*`: eles leem as preferências e o macros.json no init.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
            LegacyMigration.runAtLaunch()
        }
        let model = sharedModel
        let contextCoordinator = sharedContextCoordinator
        // BLE dos JBL: só no app real, o teste nunca procura fone.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
            sharedJBLDiscovery.start()
        }
        AppDependencyManager.shared.add(dependency: model)
        AppDependencyManager.shared.add(dependency: contextCoordinator)
    }

    private var menuBarInserted: Binding<Bool> {
        Binding(
            get: { sharedPreferences.showInMenuBar },
            set: { sharedPreferences.setShowInMenuBar($0) }
        )
    }

    var body: some Scene {
        Window("qcy.window", id: "main") {
            MainWindowView(
                registry: sharedDeviceRegistry,
                soundModel: sharedSoundModel,
                model: sharedModel,
                preferences: sharedPreferences,
                macroStore: sharedMacroStore,
                contextCoordinator: sharedContextCoordinator
            )
        }
        .windowResizability(.contentSize)
        .commands {
            // Cmd+Q com a barra de menu ligada só fecha as janelas; "Encerrar" do popover e o Dock encerram de verdade.
            CommandGroup(replacing: .appTermination) {
                Button("qcy.menu.quitApp") {
                    if sharedPreferences.keepsRunningOnQuitShortcut {
                        NSApplication.shared.windows.forEach { $0.close() }
                    } else {
                        NSApplication.shared.terminate(nil)
                    }
                }
                .keyboardShortcut("q")
            }
        }

        MenuBarExtra(isInserted: menuBarInserted) {
            QCYMenuBarPopover(
                model: sharedModel,
                soundModel: sharedSoundModel,
                registry: sharedDeviceRegistry,
                appAudioModel: sharedAppAudioModel,
                openMainWindow: {
                    openWindow(id: "main")
                    NSApplication.shared.activate(ignoringOtherApps: true)
                },
                quitApp: { NSApplication.shared.terminate(nil) }
            )
        } label: {
            if let primary = sharedDeviceRegistry.primary(playingOutputName: sharedSoundModel.defaultOutputName) {
                // Largura fixa por quantidade de componentes: se o item muda de tamanho ao aparecer a porcentagem,
                // o macOS ancora o popover na posição antiga e ele abre deslocado. O MenuBarExtra descarta símbolo
                // embutido em Text e descarta o símbolo `lb.*`: NSImage template ao lado do texto, na mesma linha
                // de base.
                // Com a bateria escondida, sobra só o ícone de saída; a largura fixa deixa de existir (nil).
                let batteries = sharedPreferences.showBatteryInMenuBar ? primary.batteries : []
                let label = BatteryLabel.text(for: batteries)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    if sharedSoundModel.isPlayingOnBluetooth {
                        MenuBarHeadphonesIcon(isConnected: true, slash: sharedSoundModel.muteProgress)
                    } else {
                        MenuBarSpeakerIcon(
                            volume: sharedSoundModel.volume,
                            canSetVolume: sharedSoundModel.canSetVolume,
                            slash: sharedSoundModel.muteProgress
                        )
                    }
                    if batteries.contains(where: \.isCharging) {
                        Image(systemName: "bolt.fill")
                    }
                    if !label.isEmpty {
                        Text(label)
                            .monospacedDigit()
                    }
                }
                .frame(width: BatteryLabel.width(for: batteries), alignment: .leading)
            } else {
                // Largura fixa cobre o símbolo mais largo (`speaker.wave.3`) para o popover não deslocar ao arrastar.
                MenuBarSpeakerIcon(
                    volume: sharedSoundModel.volume,
                    canSetVolume: sharedSoundModel.canSetVolume,
                    slash: sharedSoundModel.muteProgress
                )
                .frame(width: MenuBarGlyph.canvas.width, alignment: .center)
                .accessibilityLabel("qcy.sound.system.title")
            }
        }
        .menuBarExtraStyle(.window)

        Settings {
            QCYSettingsView(preferences: sharedPreferences)
        }
    }
}

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // O host dos testes é o app: sem isso ele escaneia Bluetooth, toca no áudio e muda a política nos testes.
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        sharedPreferences.applyActivationPolicy()
        sharedModel.start()
        sharedSoundModel.start()
        sharedAppAudioModel.start()
        sharedDeviceRegistry.outputNames = { sharedSoundModel.outputs.map(\.name) }
        sharedMacroCoordinator.start()
        sharedContextCoordinator.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        sharedContextCoordinator.stop()
        sharedMacroCoordinator.stop()
        sharedAppAudioModel.stop()
        sharedSoundModel.stop()
    }
}

/// Instâncias únicas: o ciclo de vida no `AppDelegate`, a janela e o item da barra de menu enxergam o mesmo estado.
@MainActor private let sharedNotifier = UNBatteryNotifier()
@MainActor private let sharedPreferences = PreferencesModel(notifier: sharedNotifier)
@MainActor private let sharedMacroStore = MacroStore()
@MainActor private let sharedMacroCoordinator = MacroCoordinator(store: sharedMacroStore)
@MainActor private let sharedSoundModel = SoundModel()
@MainActor private let sharedAppAudioModel = AppAudioModel(
    source: AppAudioDiscovery(),
    controller: AppAudioTapController()
)
@MainActor private let sharedModel = QCYViewModel(
    link: QCYClient(),
    isReadOnly: CommandLine.arguments.contains("--read-only"),
    notifier: sharedNotifier,
    alertSettings: { sharedPreferences.batteryAlertSettings },
    macroStore: sharedMacroStore
)
@MainActor private let sharedDeviceRegistry = DeviceRegistry(devices: [sharedModel])
@MainActor private let sharedJBLDiscovery = JBLDiscovery(
    link: JBLBLEClient(),
    registry: sharedDeviceRegistry,
    notifier: sharedNotifier,
    alertSettings: { sharedPreferences.batteryAlertSettings }
)
@MainActor private let sharedContextCoordinator = ContextRuleCoordinator(
    model: sharedModel,
    preferences: sharedPreferences
)
