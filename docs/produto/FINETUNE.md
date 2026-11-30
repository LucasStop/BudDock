# Mapeamento do FineTune

Fonte: [ronitsingh10/FineTune](https://github.com/ronitsingh10/FineTune) (v1.9.0, 2026-07-09; ~10,3 mil estrelas; ~191 issues abertas; Swift; macOS 15+). Lido por `gh api` (árvore, README, guias, entitlements, Info.plist e os arquivos do motor de áudio). Não foi compilado nem executado.

## Licença: só ideias, nunca código

FineTune é GPL-3.0. BudDock é MIT. Copiar ou adaptar trecho de código contaminaria o BudDock com GPL. Regra: usar o mapa abaixo como especificação de comportamento e reescrever do zero a partir das APIs públicas da Apple. Forks como Aurel e Decibel declaram "derivado sob GPL-3.0" justamente por isso.

## O que o app é

Mixer de som na barra de menu: volume por app (com boost até 4x), roteamento por app para uma ou várias saídas, EQ de 10 bandas por app, correção AutoEQ por fone, loudness, teclas de mídia com HUD próprio, controle de entrada (microfone), URL schemes. Sem bateria nem protocolo de fone.

## Como funciona por dentro

### Volume e roteamento por app (o núcleo)
- API pública do macOS 14.2+: `CATapDescription` + `AudioHardwareCreateProcessTap`. Um tap por processo de áudio, com `muteBehavior = .mutedWhenTapped` (o app original fica mudo e o FineTune reemite o som já processado).
- Dois modos de tap: mixdown estéreo (`stereoMixdownOfProcesses`) ou tap de um stream específico de um dispositivo (`CATapDescription(processes:deviceUID:stream:)`).
- O tap alimenta um aggregate device privado (`isPrivate`, nome `FineTune-*`) criado com `AudioHardwareCreateAggregateDevice`; um IOProc (`AudioDeviceCreateIOProcIDWithBlock`) lê o tap, aplica ganho/EQ/limitador e escreve na saída.
- Sem driver virtual, sem extensão de kernel. Esse é o contraste com Background Music e eqMac, que instalam driver.

### Saída múltipla
- O aggregate lista vários sub-dispositivos (`kAudioAggregateDeviceSubDeviceListKey`), com `isStacked = true` para espelhar o mesmo áudio em todos. O primeiro é o dispositivo de clock; os demais usam compensação de deriva (`kAudioSubDeviceDriftCompensationKey`).
- Restrições do CoreAudio que o código documenta: aggregate não aninha aggregate (os aggregates do usuário são "achatados" em seus sub-dispositivos); `stacked` colapsa multicanal para um par estéreo; o callback só coloca áudio em canal preferido quando há exatamente uma stream de saída.
- Bluetooth: compensação de deriva do tap fica desligada quando a saída é BT (mesmo clock; ligada gera estalo rítmico de ~0,7 s). Mudança de perfil A2DP/HFP (chamada) troca a taxa de amostragem e exige recriar o aggregate; não dá para ajustar ao vivo.

### Robustez (a parte cara de acertar)
- Troca de dispositivo sem corte: crossfade de potência igual entre dois taps simultâneos (`CrossfadeState`: warmingUp, crossfading), com fallback "destrutivo" (silencia, recria, rampa de volta).
- Comporta de saída: soft-start de 40 ms quando o áudio sai do silêncio, rearma após 200 ms de silêncio.
- Limitador suave contra clipping do boost.
- `CrashGuard`: handler de SIGABRT/SIGSEGV/SIGBUS/SIGTRAP destrói os aggregates em buffer C fixo (async-signal-safe), porque um tap `mutedWhenTapped` órfão deixa o app mudo para sempre.
- `OrphanedTapCleanup`: no launch apaga aggregates `FineTune-*` de sessões mortas.
- Monitor de saúde periódico, cooldown contra recriação em loop, `EchoTracker` (contagem por UID para ignorar o eco do próprio `setDefaultDevice`).
- Realtime-safety: estado entre threads em variáveis `nonisolated(unsafe)` (leituras alinhadas atômicas), callback sem alocar, sem lock, sem log.

### Descoberta de apps
- `kAudioHardwarePropertyProcessObjectList`; filtra daemons do sistema.
- Processo auxiliar (helper do Chrome/Safari) mapeado ao app dono com a API privada de responsabilidade (`responsibility_get_pid_responsible_for_pid` via `dlsym`) e, se falhar, subindo a árvore de PIDs por `sysctl`.

### Dispositivos
- Prioridade ordenável: ao conectar, só troca se o novo for mais alto; ao desconectar, cai no próximo. Janela de graça de 2 s (5 s para BT).
- Backend de volume por dispositivo em três camadas: hardware (volume virtual principal), DDC (monitores externos, controlador próprio) e software (atenua no grafo). Override manual por dispositivo para DACs USB e HDMI cujo slider de hardware não faz nada.
- Inspetor de dispositivo (taxa de amostragem com seletor, transporte, UID, aviso de hog mode), ícone por dispositivo, ocultar dispositivos.
- `BluetoothDeviceMonitor` (IOBluetooth): lista fones pareados e desconectados e conecta direto da barra (UUIDs SDP A2DP 0x110B e HFP 0x111E, timeout 12 s). Isolado em um arquivo e numa fila serial.

### Entrada e teclas
- Teclas F10 a F12 interceptadas por `CGEventTap` (exige Acessibilidade), engolidas para o HUD nativo não disparar junto, escrevendo na saída padrão pelo pipeline próprio; HUD próprio estilo Tahoe ou clássico. Funciona em saídas onde as teclas do macOS ficam cinza.
- Atalhos globais configuráveis (App Volume Up/Down/Mute age no app que está tocando, abrir o popup) via KeyboardShortcuts.
- Navegação do popup pelo teclado, rolagem do mouse nos sliders.

### Permissões e entitlements
- `NSAudioCaptureUsageDescription` (permissão "Screen & System Audio Recording"), microfone (para dispositivos com entrada), Bluetooth. Entitlements: `audio-input`, `bluetooth`, `network.client` (Sparkle e AutoEQ). Sem sandbox declarada no entitlements lido.
- Checagem de status da permissão de captura usa SPI privada do TCC (`TCCAccessPreflight`/`TCCAccessRequest` via `dlopen`), atrás da flag `ENABLE_TCC_SPI`.

### Dados e automação
- `SettingsManager` (39 KB) persiste volume, boost, mute, EQ, roteamento e seleção de dispositivos por identificador do app, inclusive para apps inativos (apps "fixados"); fixtures de versão de esquema (v10, v11) em teste.
- URL scheme `finetune://` (set-volumes, step-volume, set-mute, toggle-mute, set-device, reset), documentado para Atalhos e Raycast.
- AutoEQ: busca, parser de ParametricEQ.txt, filtros biquad; loudness por contornos ISO 226:2023 e K-weighting.

### UI, build, entrega
- SwiftUI + `FluidMenuBarExtra` (popover da barra de menu mais fluido que o `MenuBarExtra` nativo), densidade do popup (compacto, confortável, espaçoso), temas, ícone da barra com 4 estilos que reflete volume e pisca ao trocar de saída.
- Dependências: FluidMenuBarExtra 1.5.1, KeyboardShortcuts 2.4.0, Sparkle 2.8.1, swift-snapshot-testing (+ custom-dump, syntax).
- ~58 arquivos de teste: plano de aggregate, crossfade (adversarial), biquad, comporta de saída, decodificação de teclas, HUD, ícones, esquema de settings.
- Release: build assinado com Developer ID, DMG (`create-dmg`), `notarytool` com staple, appcast do Sparkle no repositório, cask no Homebrew.

## Pontos fracos conhecidos (da documentação deles)
- Apps com áudio próprio (Audio Hijack, Loopback, DAWs, VoIP, FaceTime, WhatsApp) distorcem, dão eco ou abaixam o volume sob tap: a saída é o botão "ignorar app".
- Permissão só vale depois de reiniciar o app.
- Apps com processo auxiliar: o slider pode controlar o processo errado.
- ~191 issues abertas: superfície grande, muito caso de borda de dispositivo.

## O que serve ao BudDock

| Ideia do FineTune | Valor para o BudDock | Custo e risco |
|---|---|---|
| Prioridade de dispositivos com troca automática | Alto: casa com 3b (vários fones), resolve "qual fone toca" | Baixo: só CoreAudio default device + `EchoTracker` equivalente |
| Backend de volume hardware, DDC ou software por dispositivo | Médio: hoje o slider fica "Indisponível" quando `canSetVolume` é falso | Médio: DDC é grande; começar só com override de software |
| Conectar pareado desconectado pela barra (IOBluetooth) | Alto: o BudDock já fala Bluetooth; fecha o ciclo "fone na caixa, conecta daqui" | Baixo: A2DP/HFP SDP, timeout |
| URL scheme e intents de saída | Alto: já temos App Intents; `buddock://` para script e Raycast | Baixo |
| Saída múltipla (aggregate stacked) | Médio: dois fones ao mesmo tempo é pedido real | Alto: deriva, taxa, BT SCO; só depois da 3b |
| Volume por app via process tap | Alto em valor, mas é o território do FineTune/SoundSource | Muito alto: realtime, crash guard, órfãos, 191 issues; quebra o posicionamento "leve, sem driver" do ANALISE.md |
| Teclas de mídia e HUD próprio | Descartado: decisão do Lucas de manter HUD nativo | Pede Acessibilidade |
| EQ, AutoEQ, loudness | Fora de escopo agora | Alto |
| `FluidMenuBarExtra` | Possível resposta para o popover ancorado errado/deslocado | Dependência nova; avaliar se vale |
| Release com notarização, Sparkle, cask | Alto: é o plano de distribuição; o `release.yml` deles é o mapa do nosso | Baixo, só é trabalho |

## Decisão pendente

Escopo de "controlar melhor a saída por app". Duas leituras:
1. Parar em roteamento de saída por dispositivo (prioridade, conectar pareado, saída múltipla opcional): casa com o hub de fones e dá para fazer sem tap.
2. Entrar em volume e roteamento por app (process tap): vira concorrente direto de FineTune e SoundSource, com o custo de robustez descrito acima e sem diferencial de fone.

Recomendação: 1 agora; 2 só como fase própria depois de 3b/3c, e ainda assim avaliando recomendar o FineTune em vez de refazê-lo.
