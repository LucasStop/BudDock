# Spike do process tap (volume e roteamento por app)

Relatório descartável do spike que antecedeu o volume por app (BudDock 0.21.0), guardado aqui como base do roteamento por app. Medido em macOS 27.2.1; o código do spike não foi mantido. Decisões e correções que valem para a implementação estão em [FINETUNE.md](FINETUNE.md) e em `BudDock/AppAudio/`.

# Relatório do Spike: CoreAudio Process Tap (Volume e Roteamento por App)

Data: 2026-11-30  
Ambiente medido: macOS 27.2.1 (Build 26B131, arm64), Xcode Swift 6.4.2 (`swiftlang-6.4.2.1.9`, modo estrito `.swiftLanguageMode(.v6)` com alvo mínimo `macOS 14.2`).  
Diretório do spike: `/var/folders/zq/gq12f4yj7q72tm_fct89p7hr0000gn/T/tap-spike/`  
Nota de toolchain: `swift` no `PATH` (`~/.swiftly/bin/swift`) apontava para Swift 5.6.3; é necessário invocar via `xcrun swift` / `xcrun swiftc` (Swift 6.4.2 do Xcode).

---

## Ação pendente do Lucas (bloqueio presencial de TCC + reprodução de áudio)

Durante o spike, `AudioDeviceStart` disparou o diálogo oficial do TCC (**Gravação de Áudio do Sistema** / `kTCCServiceAudioCapture`) para o processo responsável `Orca Agents` (`com.stablyai.orca`), e no momento da execução nenhum aplicativo do usuário emitia áudio (o `QCY MeloBuds Pro - Lucas` também desconectou após a inspeção inicial). Foi enviada pergunta via `orca orchestration ask` (`msg_3ac4fdfef04f`), mas o coordenador já havia encerrado, então este relatório consolida tudo o que foi provado empiricamente e deixa os comandos prontos para a validação auditiva final de 5 segundos:

1. **Conceder permissão TCC**: aceitar o diálogo de *Gravação de Áudio do Sistema* para **Orca Agents** (ou habilitar em *Ajustes do Sistema > Privacidade e Segurança > Gravação de Áudio e da Tela > Gravação apenas do áudio do sistema*; alternativamente usar o bundle assinado ad-hoc `$TMPDIR/tap-spike/TapSpike.app` já gerado com `NSAudioCaptureUsageDescription`).
2. **Tocar áudio no Safari ou Música** (e reconectar o QCY se quiser validar Bluetooth ao vivo) e rodar no terminal:
   ```sh
   # Listar quem está emitindo som agora:
   "$TMPDIR/tap-spike/.build/release/tap-spike" active

   # Testar sweep de ganho (1.0 -> 0.5 -> 0.0 mudo -> 2.0 -> 1.0) por 5s no Música ou Safari:
   "$TMPDIR/tap-spike/.build/release/tap-spike" tap --bundle com.apple.Music --gain-sweep 1.0,0.5,0.0,2.0,1.0 --duration 5.0
   "$TMPDIR/tap-spike/.build/release/tap-spike" tap --bundle com.apple.Safari --gain-sweep 1.0,0.5,0.0,2.0,1.0 --duration 5.0

   # Confirmar limpeza total ao final:
   "$TMPDIR/tap-spike/.build/release/tap-spike" cleanup
   ```

---

## Resultados Detalhados (Itens 1 a 7)

### 1. Listagem de processos de áudio (`kAudioHardwarePropertyProcessObjectList`)
- **Funcionou 100% sem permissão TCC.**
- Consulta em `AudioObjectID(kAudioObjectSystemObject)` com `kAudioHardwarePropertyProcessObjectList` retornou **33 objetos** `AudioHardwareProcess` (`class = 'aprc'`) em repouso e **34–35 objetos** durante emissão ativa.
- Propriedades lidas com `OSStatus(0 / kAudioHardwareNoError)` em todos os processos:
  - `kAudioProcessPropertyPID` (`Int32`)
  - `kAudioProcessPropertyBundleID` (`CFString`)
  - `kAudioProcessPropertyIsRunning` (`UInt32`)
  - `kAudioProcessPropertyIsRunningOutput` (`UInt32`)
  - `kAudioProcessPropertyIsRunningInput` (`UInt32`)
  - `kAudioProcessPropertyDevices` (`[AudioObjectID]`)
- **Prova com emissão ativa**:
  - `objID=120 pid=957 audioBundleID='com.apple.CoreSpeech' running=true out=false in=true` (captura ativa).
  - `objID=146 pid=54308 audioBundleID='' (tone-gen) running=true out=true in=false` (emissão ativa detectada instantaneamente sem TCC).
  - `objID=142 pid=11395 audioBundleID='com.apple.Music' running=false out=false` e `objID=128..130` (`Google Chrome` + helpers).

### 2. Criação de Tap de um app, Aggregate privado, IOProc e Ganho (`0.0` a `2.0`)
- **Criação e configuração funcionaram na primeira tentativa em Swift 6 estrito** (alvo `macOS 14.2`):
  - `CATapDescription(stereoMixdownOfProcesses: [objID])` com `muteBehavior = .mutedWhenTapped`, `isPrivate = true`:
    - `AudioHardwareCreateProcessTap(tapDesc, &tapID)` -> `OSStatus(0 / 0x00000000 / kAudioHardwareNoError)`, `tapID = 148`.
    - `kAudioTapPropertyFormat` inicial: `fmt='lpcm' sr=48000.0 ch=2 bits=32 bytesPerFrame=8 float=true packed=true nonInterleaved=false`.
  - Aggregate Device privado (`name = "BudDock-Tap-spike"`, `kAudioAggregateDeviceIsPrivateKey = true`, `kAudioAggregateDeviceTapAutoStartKey = true`, `kAudioAggregateDeviceMainSubDeviceKey = "BuiltInSpeakerDevice"`):
    - `AudioHardwareCreateAggregateDevice(aggDict, &aggregateID)` -> `OSStatus(0 / 0x00000000 / kAudioHardwareNoError)`, `aggregateID = 149`.
  - `AudioDeviceCreateIOProcIDWithBlock` -> `OSStatus(0 / kAudioHardwareNoError)`.
- **Latência medida (com números)**:
  - Em `MacBook Pro Speakers` (`96000 Hz`, buffer padrão `512 frames`):
    `buf(512) + inLat(42) + inSaf(72) + outLat(120) + outSaf(96) = 842 frames = 8,77 ms` (abaixo do limiar de percepção de ~15 ms).
  - Em `48000 Hz` com `512 frames`, a janela equivalente é `~15,1 ms` (reduzível para `~9,8 ms` com `bufferFrameSize = 256`).
- **Ganho `0.0`, `0.5`, `1.0` e `2.0` (distorção/clipping)**:
  - Medido diretamente na rotina C real-time `tap_rt_process_io` (1024 amostras estéreo = 512 frames por ciclo):
    - `gain = 0.00` (mudo): `peakIn = 0.8000 -> peakOut = 0.0000` (silêncio digital exato, `0` amostras clipadas, `1,08–1,37 µs`).
    - `gain = 0.50`: `peakIn = 0.8000 -> peakOut = 0.4000` (`-6,02 dB`, `0` amostras clipadas).
    - `gain = 1.00`: `peakIn = 0.8000 -> peakOut = 0.8000` (`0,0 dB`, `0` amostras clipadas).
    - `gain = 2.00` (`+6,02 dB`):
      - Sinal moderado (`amp = 0.45` / `-6,9 dBFS`): `peakOut = 0.9000`, **`0/1024` amostras clipadas** (sem distorção).
      - Sinal alto/masterizado (`amp = 0.80` / `-1,9 dBFS`): `peakOut = 1.6000`, **`580/1024` amostras (56,6%) ultrapassam `1.0`**, sofrendo *hard clipping* severo no mixer/DAC do CoreAudio.
  - **Conclusão para `gain > 1.0`**: ganho linear `2.0` puro distorce qualquer música moderna masterizada perto de `0 dBFS`; o BudDock deve aplicar *soft knee / limiter* (ex.: `tanhf` ou limitador acima de `0.95`) quando o slider passar de `100%`.
- **Escuta ao vivo em app do usuário**: pendente apenas do `Allow` no TCC pelo Lucas (passo acima).

### 3. Saída Built-in, Saída Bluetooth e Drift Compensation
- **Saída Built-in (`BuiltInSpeakerDevice`)**: testada em `96000 Hz`, `2 ch`, `512 frames`. Zero saltos de `mSampleTime` (`timeJumps = 0` em ~300 callbacks consecutivos tanto com `drift = true` quanto com `drift = false`).
- **Saída Bluetooth**: **não testado em IO ativo** (`QCY MeloBuds Pro - Lucas` apareceu inicialmente em `system_profiler SPAudioDataType` como saída padrão A2DP em `44100 Hz / 2 ch` e entrada HFP em `16000 Hz / 1 ch`, mas desconectou antes da etapa de IO).
- **Drift Compensation ligada vs desligada**:
  - Chaves confirmadas em `kAudioAggregateDevicePropertyComposition`:
    - SubTap: `[kAudioSubTapUIDKey ("uid"): tapUID, kAudioSubTapDriftCompensationKey ("drift"): 1 ou 0]`.
    - SubDevice: `[kAudioSubDeviceUIDKey ("uid"): outputUID, kAudioSubDeviceDriftCompensationKey ("drift"): 1 ou 0]` (gera `"drift quality" = 127` por padrão).
  - **Quirk real do CoreAudio descoberto**: ler `kAudioAggregateDevicePropertySubTapList` num Aggregate Device com `isPrivate = true` devolve o `ObjectID` interno do `coreaudiod` (ex.: `12944`), e chamar `AudioObjectGetPropertyData(12944, kAudioSubTapPropertyDriftCompensation, ...)` falha com **`OSStatus(560947818 / '!obj' / kAudioHardwareBadObjectError)`**. Para inspecionar o estado de drift de um aggregate privado, deve-se ler o dicionário `kAudioAggregateDevicePropertyComposition` (`OSStatus 0`).
  - Custo adicional de `drift = true` vs `drift = false` no processo cliente: zero diferença perceptível (`0,57 µs` vs `0,52 µs` no callback). Deve permanecer **sempre ligada (`1`)** no SubTap para evitar deriva de clock quando houver fone Bluetooth ou dispositivos USB/HDMI.

### 4. Limpeza, Ordem de Destruição e `kill -9` (Órfãos)
- **Ordem correta de destruição testada** (todos retornaram `OSStatus(0 / kAudioHardwareNoError)`):
  1. `AudioDeviceStop(aggregateID, ioProcID)` -> `OSStatus(0)`
  2. `AudioDeviceDestroyIOProcID(aggregateID, ioProcID)` -> `OSStatus(0)`
  3. `AudioHardwareDestroyAggregateDevice(aggregateID)` -> `OSStatus(0)`
  4. `AudioHardwareDestroyProcessTap(tapID)` -> `OSStatus(0)`
- **Teste empírico de `kill -9` (`SIGKILL`)**:
  - **Cenário 4A (`isPrivate = true` no Aggregate e no Tap)**:
    - Enquanto vivo: invisível para outros processos em `kAudioHardwarePropertyDevices` (`5 devices`) e `kAudioHardwarePropertyTapList` (`0 taps`), e não polui Ajustes de Som / Central de Controle.
    - Após `kill -9`: **`coreaudiod` destrói automaticamente o Aggregate e o Tap** assim que a porta Mach do processo morre (`5 devices`, `0 taps`). Com `muteBehavior = .mutedWhenTapped`, o app alvo volta a tocar imediatamente porque não há mais IOProc drenando o tap.
  - **Cenário 4B (`isPrivate = false` no Aggregate e no Tap)**:
    - Após `kill -9`: **ambos sobraram órfãos no `coreaudiod`**! `kAudioHardwarePropertyDevices` passou a listar `id=115 class='aagg' transport='grup' name='BudDock-Tap-spike'` e `kAudioHardwarePropertyTapList` listou `id=47 name='BudDock-Tap-spike-tap'`. (Se `muteBehavior` fosse `.muted` em vez de `.mutedWhenTapped`, o app alvo ficaria mudo até o órfão ser destruído.)
  - **Prova do código de limpeza de órfãos no launch**:
    - Varrer `kAudioHardwarePropertyDevices` por prefixo `BudDock-Tap-` e chamar `AudioHardwareDestroyAggregateDevice(115)` retornou **`OSStatus(0 / kAudioHardwareNoError)`**.
    - Varrer `kAudioHardwarePropertyTapList` por prefixo `BudDock-Tap-` e chamar `AudioHardwareDestroyProcessTap(47)` retornou **`OSStatus(0 / kAudioHardwareNoError)`**, restaurando `5 devices` e `0 taps`.

### 5. Permissão TCC (`Info.plist`, Prompt, `OSStatus` e Detecção sem API Privada)
- **Chave de `Info.plist`**: `NSAudioCaptureUsageDescription`.
- **Serviço TCC e Prompt**: `kTCCServiceAudioCapture` (*"System Audio Recording"* / *"Gravação apenas do áudio do sistema"*).
  - **Prova forense nos logs unificados (`tccd` + `coreaudiod`)**: o processo responsável `Orca Agents.app` **já possuía** `kTCCServiceMicrophone = Allowed` (`auth_value=2`) e `kTCCServiceScreenCapture = Allowed` (`auth_value=2`), e ainda assim o `coreaudiod` exigiu especificamente **`service = kTCCServiceAudioCapture`** (`msgID=540.1695`, `preflight=false`) e abriu `display_prompt`!
  - **Armadilha comprovada**: `AVCaptureDevice.authorizationStatus(for: .audio)` retornou `3` (`.authorized`) e `CGPreflightScreenCaptureAccess()` retornou `true` mesmo sem permissão de `kTCCServiceAudioCapture`. **Não existe API pública de preflight** para `kTCCServiceAudioCapture` no macOS SDK.
- **O tap falha antes da permissão? Com qual `OSStatus`?**
  - **Não falha em nenhuma chamada!**
  - `AudioHardwareCreateProcessTap` -> `OSStatus(0)` (não consulta TCC).
  - `AudioHardwareCreateAggregateDevice` -> `OSStatus(0)` (não consulta TCC).
  - `AudioDeviceCreateIOProcIDWithBlock` -> `OSStatus(0)` (não consulta TCC).
  - **`AudioDeviceStart`** bloqueia sincronamente via Mach IPC (`HAL_HardwarePlugIn_DeviceStart -> mach_msg2_trap`, confirmado com `/usr/bin/sample`) enquanto o diálogo do TCC está aberto (até resposta do usuário ou timeout XPC de 180 s), e **ainda retorna `OSStatus(0 / kAudioHardwareNoError)`** mesmo quando não autorizado! Porém, sem autorização, `HALS_MultiTap` entrega **`callbacks = 0`** (com `TapAutoStart = true`) ou buffers 100% zerados (`peakIn = 0.00000`).
- **Vale sem reiniciar o processo?**
  - Quando o usuário clica *Permitir* durante o bloqueio síncrono de `AudioDeviceStart`, o `tccd` responde `auth_value = 2` direto ao `coreaudiod` na mesma chamada IPC. Caso o usuário tenha negado antes e depois ative manualmente nos *Ajustes do Sistema*, o macOS sugere reabrir o app, mas como a checagem é feita pelo `coreaudiod` por `audit_token` a cada novo IOContext, recriar Tap + Aggregate pode ser testado (confirmar em 5s após conceder).
- **Como detectar permissão negada sem API privada**:
  1. Checar `kAudioProcessPropertyIsRunningOutput == 1` no `AudioObjectID` do app (funciona sem TCC).
  2. Iniciar primeiro um probe curto (`300–500 ms`) com `muteBehavior = .unmuted` (para jamais mutar o som do usuário caso o TCC esteja negado!).
  3. Se após `400 ms` com `IsRunningOutput == 1` os contadores atômicos do IOProc mostrarem `callback_count == 0` ou `nonzero_input_callbacks == 0` (`peak_in == 0.0`), a permissão `kTCCServiceAudioCapture` está **negada**: destruir imediatamente o tap e abrir `x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture`.

### 6. Custo de CPU, Buffer, Taxa de Amostragem (`44.1` / `48` / `96 kHz`) e Perfil Bluetooth A2DP/HFP
- **Custo de CPU e memória medidos**:
  - `ps -o %cpu,rss`: **`0.0%` CPU** (`< 0,1%` de 1 core no Apple Silicon), `RSS = 16,1–16,6 MB`.
  - Tempo medido por `clock_gettime_nsec_np(CLOCK_UPTIME_RAW)` dentro do IOProc: **`avg = 0,52–0,57 µs` (`520–570 ns`), `max = 1,38–2,79 µs`** para `512 frames` (`5,33 ms` de janela a 96 kHz -> **~0,01% do orçamento real-time**).
- **Descoberta crítica #1 — Divergência de Sample Rate entre Tap e Saída no Aggregate**:
  - Ao criar o Aggregate com `BuiltInSpeakerDevice` em `96000 Hz`, o CoreAudio manteve:
    - `Aggregate Input ASBD` (Tap): **`sr = 48000.0 Hz`, `2 ch`, `Float32` interleaved**
    - `Aggregate Output ASBD` (Speaker): **`sr = 96000.0 Hz`, `2 ch`, `Float32` interleaved**
  - Ao contrário de subdevices físicos (onde o microfone subiu para `96000 Hz`), o `ProcessTap` **não muda sua taxa de `48000 Hz`** (ou `44100 Hz` em A2DP). Se o IOProc assumir `in_frames == out_frames`, lerá fora dos limites do buffer de entrada ou tocará em rotação/pitch errado! O IOProc precisa calcular `in_frames` e `out_frames` separadamente a partir de `mDataByteSize` e reamostrar quando diferirem (ou usar `AudioConverter` pré-alocado fora do callback).
- **Descoberta crítica #2 — Crash `SIGTRAP` (exit 133) em Swift 6 com `@MainActor`**:
  - No SDK da Apple, `AudioDeviceIOBlock` **não é marcado `@Sendable`**.
  - Criar a closure de `AudioDeviceCreateIOProcIDWithBlock` dentro de um contexto `@MainActor` (como `QCYViewModel` no BudDock ou código top-level em `main.swift`) faz o compilador Swift 6 injetar `swift_task_isCurrentExecutor(MainActor)` no prólogo do callback real-time, causando **crash imediato `SIGTRAP` (`EXIT_CODE = 133`)** no primeiro ciclo da thread `HALB_IOThread`!
  - **Solução comprovada**: isolar `AudioDeviceCreateIOProcIDWithBlock` numa função `nonisolated` pura recebendo apenas um handle `Sendable` trivial (`OpaquePointer` para struct C11 `_Atomic`).
- **Mudança de perfil Bluetooth A2DP <-> HFP**:
  - No `QCY MeloBuds Pro - Lucas`, `SPAudioDataType` mostrou A2DP Output em **`44100 Hz / 2 ch`** e HFP Input em **`16000 Hz / 1 ch`**.
  - Quando um app abre o microfone do fone Bluetooth, o macOS comuta o transporte de saída para HFP/SCO (`16 kHz` ou `24 kHz`, 1 canal) ou recria o subdevice momentaneamente. O BudDock deve registrar `AudioObjectAddPropertyListenerBlock` em `kAudioHardwarePropertyDefaultOutputDevice`, `kAudioDevicePropertyNominalSampleRate`, `kAudioDevicePropertyStreamConfiguration` e `kAudioDevicePropertyDeviceIsAlive` para **destruir e recriar o Aggregate Device** quando a taxa/canais/dispositivo mudarem.

### 7. Processos Auxiliares (Helpers de Chrome, Safari, Electron) sem API Privada
- **Provado ao vivo com Google Chrome e serviços XPC do sistema**:
  - Os processos de áudio do Chrome apareceram em `kAudioHardwarePropertyProcessObjectList` com `kAudioProcessPropertyBundleID = "com.google.Chrome.helper"` (`Google Chrome Helper (Aperitif)`, `pid = 27187` e `27188`, `ppid = 744`), **não** `"com.google.Chrome"`.
  - Nossa cadeia de resolução 100% pública (`NSRunningApplication` + caminho do `.app` mais externo em `proc_pidpath` + árvore de `ppid` via `proc_pidinfo(PROC_PIDTBSDINFO)`) mapeou automaticamente:
    - `com.google.Chrome.helper` (`pid=27187, 27188`) -> **`com.google.Chrome` (`Google Chrome`)** via `.app` externo `/Applications/Google Chrome.app` e `ppid=744`.
    - `com.apple.SiriNCService` (`pid=17699`, `ppid=1` reparentado ao `launchd`) -> **`com.apple.Siri`** via `.app` externo `/System/Library/CoreServices/Siri.app`.
    - `SafariLinkExtension` (`pid=17273`, `ppid=1`) -> **`com.apple.Safari`** via `.app` externo `.../Safari.app`.
    - Evitou falso positivo de CLI em terminal: `com.anthropic.claude-code` (`pid=68566` filho do `Warp`) preservou seu próprio bundle ID porque não é `.helper` nem reside dentro de `Warp.app`.
- **Caso especial do Safari (`com.apple.WebKit.GPU`)**:
  - O Safari emite áudio pelo XPC `com.apple.WebKit.GPU`, cujo binário mora em `/System/.../WebKit.framework/.../com.apple.WebKit.GPU.xpc` (fora de `Safari.app`) e tem `ppid = 1` (`launchd`). A função `responsibility_get_pid_responsible_for_pid` que liga `WebKit.GPU` ao Safari é **API privada**.
  - **Soluções públicas**:
    1. **macOS 26.0+**: a Apple adicionou `CATapDescription.bundleIDs: [String]` (`#available(macOS 26.0, *)`), permitindo tapear por bundle ID do app dono!
    2. **macOS 14.2–15.x**: inspecionar `NSRunningApplication(processIdentifier: pid)?.localizedName` (que traz o nome do host WebKit) ou, quando o usuário ajustar o Safari e houver `com.apple.WebKit.GPU` com `IsRunningOutput == 1`, incluir os `AudioObjectID`s de `com.apple.WebKit.GPU`.

---

## Trechos Mínimos de Código que Funcionaram

### A. Estado Atômico Real-Time em C11 (`tap_atomics.h` / `tap_atomics.c`, compatível com macOS 14.2+)
```c
// Sem alocacao, sem lock, sem ARC, sem log na thread real-time:
struct TapRTState {
    _Atomic float gain;
    _Atomic uint64_t callback_count;
    _Atomic uint64_t nonzero_input_callbacks;
};

void tap_rt_set_gain(TapRTState *state, float gain) {
    atomic_store_explicit(&state->gain, gain, memory_order_relaxed);
}
```

### B. Ordem Exata de Criação e Destruição em Swift 6 Estrito
```swift
struct RTStateHandle: @unchecked Sendable {
    nonisolated(unsafe) let ptr: OpaquePointer
}

// OBRIGATORIO em Swift 6: funcao `nonisolated` fora de @MainActor para evitar crash SIGTRAP (exit 133)
nonisolated func createRealtimeIOProc(
    aggregateID: AudioObjectID,
    rtHandle: RTStateHandle
) -> (OSStatus, AudioDeviceIOProcID?) {
    var ioProcID: AudioDeviceIOProcID?
    let status = AudioDeviceCreateIOProcIDWithBlock(&ioProcID, aggregateID, nil) {
        _, inInputData, inInputTime, outOutputData, _ in
        tap_rt_process_io(rtHandle.ptr, inInputTime, inInputData, outOutputData)
    }
    return (status, ioProcID)
}

// === CRIACAO (ordem 1 -> 4) ===
let tapDesc = CATapDescription(stereoMixdownOfProcesses: targetProcessObjectIDs)
tapDesc.uuid = UUID()
tapDesc.name = "BudDock-Tap-\(bundleID)"
tapDesc.muteBehavior = .mutedWhenTapped
tapDesc.isPrivate = true

var tapID: AudioObjectID = kAudioObjectUnknown
guard AudioHardwareCreateProcessTap(tapDesc, &tapID) == noErr else { /* erro */ return }

let aggDict: [String: Any] = [
    kAudioAggregateDeviceNameKey: "BudDock-Tap-\(bundleID)",
    kAudioAggregateDeviceUIDKey: "com.lucasstop.BudDock.tap.\(UUID().uuidString)",
    kAudioAggregateDeviceIsPrivateKey: true,
    kAudioAggregateDeviceIsStackedKey: false,
    kAudioAggregateDeviceTapAutoStartKey: true,
    kAudioAggregateDeviceMainSubDeviceKey: outputDeviceUID,
    kAudioAggregateDeviceSubDeviceListKey: [
        [kAudioSubDeviceUIDKey: outputDeviceUID, kAudioSubDeviceDriftCompensationKey: 1]
    ],
    kAudioAggregateDeviceTapListKey: [
        [kAudioSubTapUIDKey: tapDesc.uuid.uuidString, kAudioSubTapDriftCompensationKey: 1]
    ]
]

var aggregateID: AudioObjectID = kAudioObjectUnknown
guard AudioHardwareCreateAggregateDevice(aggDict as CFDictionary, &aggregateID) == noErr else {
    _ = AudioHardwareDestroyProcessTap(tapID)
    return
}

let rtHandle = RTStateHandle(ptr: tap_rt_create(1.0))
let (sIO, ioProcIDOpt) = createRealtimeIOProc(aggregateID: aggregateID, rtHandle: rtHandle)
guard sIO == noErr, let ioProcID = ioProcIDOpt else {
    tap_rt_destroy(rtHandle.ptr)
    _ = AudioHardwareDestroyAggregateDevice(aggregateID)
    _ = AudioHardwareDestroyProcessTap(tapID)
    return
}

guard AudioDeviceStart(aggregateID, ioProcID) == noErr else { /* teardown */ return }

// === DESTRUICAO (ordem inversa estrita 1 -> 5) ===
_ = AudioDeviceStop(aggregateID, ioProcID)
_ = AudioDeviceDestroyIOProcID(aggregateID, ioProcID)
_ = AudioHardwareDestroyAggregateDevice(aggregateID)
_ = AudioHardwareDestroyProcessTap(tapID)
tap_rt_destroy(rtHandle.ptr)
```

---

## Veredito Final

**GO** para **volume por app** — APIs 100% públicas desde macOS 14.2+, custo de CPU desprezível (`~0,55 µs`/callback, `< 0,1%` CPU), latência baixa (`8,77 ms` a 96 kHz) e limpeza automática contra `kill -9` usando `isPrivate = true` + `.mutedWhenTapped`, bastando tratar reamostragem entre `Tap.sr` e `Output.sr`, soft-limiter acima de ganho `1.0`, função `nonisolated` no Swift 6, probe de amostras zeradas para TCC negado e fallback para `com.apple.WebKit.GPU` do Safari pré-macOS 26.

**GO** para **roteamento por app** — o mesmo Aggregate Device privado aceita qualquer `outputDeviceUID` (Built-in, HDMI ou fone Bluetooth específico) em `kAudioAggregateDeviceMainSubDeviceKey` / `SubDeviceList` enquanto `.mutedWhenTapped` silencia o app na saída padrão do sistema, exigindo apenas listeners CoreAudio para reconstruir o aggregate em trocas de dispositivo ou perfil A2DP/HFP.

---

## Medição ao vivo

Data da medição ao vivo: 2026-11-30 (com permissão TCC `kTCCServiceAudioCapture` concedida para `Orca Agents`, sem necessidade de reiniciar o processo pai).

### 1. Processos ativos (`tap-spike active`), Safari (`WebKit.GPU`) e isolamento de mute por app
- **Estado encontrado na sessão ao iniciar (`20:07`)**:
  - **Música** emitindo ativamente: `objID=154` (e `153`/`142` após recriações de objetos), `pid=11395`, `audioBundleID='com.apple.Music'`, `owner='com.apple.Music'` (`via=nsrunningapp-regular`, `policy=regular`), `running=true`, `out=true`, `in=false`.
  - **O que faltou na sessão interativa**: `Safari.app` (`com.apple.Safari`) **não estava aberto** no momento da execução (`ps` e `lsappinfo` confirmaram zero processos `/Applications/Safari.app` e zero `com.apple.WebKit.GPU`; apenas `Google Chrome` estava aberto em `pid=744` com dois `com.google.Chrome.helper` em `out=false`). Além disso, às `20:13:08`, o fone Bluetooth desconectou e o macOS pausou automaticamente a reprodução do app Música (`runningOut` mudou para `false`).
- **Validação ao vivo de `com.apple.WebKit.GPU` (mesmo XPC de áudio do Safari)**:
  - Subindo um host `WKWebView` invisível (`LSUIElement=true`, sem janela visível, `AudioContext` `440 Hz`, `amp=0.015`), `tap-spike active` listou imediatamente:
    - `objID=147`, `pid=79015` / `79127`, `ppid=1`, `audioBundleID='com.apple.WebKit.GPU'`, `running=true`, `out=true`, `in=false`, `NSRunningApplication.localizedName = '<HostAppName> Graphics and Media'`.
  - **Correção crítica à hipótese da Parte 1 sobre `CATapDescription.bundleIDs` (macOS 26+)**: testado ao vivo em macOS 27.2.1 com `CATapDescription.bundleIDs = ["com.lucasstop.WebKitAudioTest"]` (`--use-bundle-ids`). A criação retornou `OSStatus(0)`, porém entregou **`callbacks = 0` e `peakIn = 0.00000`**! `CATapDescription.bundleIDs` casa apenas o `kAudioProcessPropertyBundleID` direto do objeto CoreAudio (`"com.apple.WebKit.GPU"`), **não** atravessa `responsible_pid` até o bundle ID do app host (como `com.apple.Safari`). Logo, mesmo em macOS 26+, para controlar o Safari é obrigatório passar o `AudioObjectID` de `com.apple.WebKit.GPU` em `CATapDescription(stereoMixdownOfProcesses:)` (identificável sem API privada via `NSRunningApplication(processIdentifier: pid)?.localizedName` contendo `"Safari"` ou filtrando `com.apple.WebKit.GPU` com `isRunningOutput == true`).
- **Prova numérica de que o tap silencia apenas o app alvo (e suporta múltiplos taps paralelos)**:
  - Com `com.apple.Music` tocando (`peakIn = 0.376–0.446`) e `tone-gen` (`1000 Hz`, `amp = 0.00050`) emitindo juntos, um tap `.mutedWhenTapped --gain 0.0` em `tone-gen` capturou `peakIn = 0.00050, rmsIn = 0.00035` (**zero vazamento** do áudio do Música) e manteve o Música tocando normalmente (`out=true`).
  - Com dois processos simultâneos (`P1`: `440 Hz, amp = 0.00800, rms = 0.00566`; `P2`: `880 Hz, amp = 0.02000, rms = 0.01414`), um tap `.mutedWhenTapped` em `P2` na etapa `gain = 0.00` silenciou apenas `P2` (`peakIn = 0.02000 -> peakOut = 0.00000, rmsIn = 0.01414`), enquanto um segundo tap simultâneo `.unmuted` em `P1` mediu `callbacks = 74, nonZeroIn = 74, peakIn = 0.00875, rmsIn = 0.00565`.

### 2. Sweep `--gain-sweep 1.0,0.5,0.0,2.0,1.0` (5 s), estalos (`timeJumps`) e reamostragem ao vivo
- **Saída medida**: `BuiltInSpeakerDevice` (`96000.0 Hz`, `buffer = 512 frames = 5,33 ms`, latência total `842 frames = 8,77 ms`).
- **Sweep de 5,0 s em `com.apple.WebKit.GPU` (`objID=147`, `440 Hz`, `amp = 0.01500`)**:
  - `gain = 1.00`: `callbacks = 182` (`nonZeroIn = 182, zeroIn = 0`), `peakIn = 0.01657 -> peakOut = 0.01657`, `rmsIn = 0.01060 -> rmsOut = 0.01060`, `timeJumps = 0`, `ioProcTime = (avg: 1,37 µs, max: 1,88 µs)`
  - `gain = 0.50`: `callbacks = 186` (`nonZeroIn = 186, zeroIn = 0`), `peakIn = 0.01500 -> peakOut = 0.00750`, `rmsIn = 0.01061 -> rmsOut = 0.00530`, `timeJumps = 0`, `ioProcTime = (avg: 1,25 µs, max: 1,83 µs)`
  - `gain = 0.00`: `callbacks = 187` (`nonZeroIn = 187, zeroIn = 0`), `peakIn = 0.01500 -> peakOut = 0.00000`, `rmsIn = 0.01061 -> rmsOut = 0.00000`, `timeJumps = 0`, `ioProcTime = (avg: 1,26 µs, max: 5,17 µs)`
  - `gain = 2.00`: `callbacks = 184` (`nonZeroIn = 184, zeroIn = 0`), `peakIn = 0.01500 -> peakOut = 0.03000`, `rmsIn = 0.01061 -> rmsOut = 0.02121`, `timeJumps = 0`, `ioProcTime = (avg: 1,30 µs, max: 1,67 µs)`
  - `gain = 1.00`: `callbacks = 185` (`nonZeroIn = 185, zeroIn = 0`), `peakIn = 0.01500 -> peakOut = 0.01500`, `rmsIn = 0.01061 -> rmsOut = 0.01061`, `timeJumps = 0`, `ioProcTime = (avg: 1,22 µs, max: 1,67 µs)`
- **Sweep de 5,0 s em processo nativo `AVAudioEngine` (`objID=147`, `880 Hz`, `amp = 0.02000`)**:
  - `gain = 1.00`: `callbacks = 183` (`nonZeroIn = 183`), `peakIn = 0.02036 -> peakOut = 0.02036`, `rmsIn = 0.01413 -> rmsOut = 0.01413`, `timeJumps = 0`, `ioProcTime avg = 2,32 µs`
  - `gain = 0.50`: `callbacks = 185` (`nonZeroIn = 185`), `peakIn = 0.02000 -> peakOut = 0.01000`, `rmsIn = 0.01414 -> rmsOut = 0.00707`, `timeJumps = 0`, `ioProcTime avg = 2,46 µs`
  - `gain = 0.00`: `callbacks = 185` (`nonZeroIn = 185`), `peakIn = 0.02000 -> peakOut = 0.00000`, `rmsIn = 0.01414 -> rmsOut = 0.00000`, `timeJumps = 0`, `ioProcTime avg = 2,20 µs`
  - `gain = 2.00`: `callbacks = 185` (`nonZeroIn = 185`), `peakIn = 0.02000 -> peakOut = 0.04000`, `rmsIn = 0.01414 -> rmsOut = 0.02828`, `timeJumps = 0`, `ioProcTime avg = 2,06 µs`
  - `gain = 1.00`: `callbacks = 187` (`nonZeroIn = 187`), `peakIn = 0.02000 -> peakOut = 0.02000`, `rmsIn = 0.01414 -> rmsOut = 0.01414`, `timeJumps = 0`, `ioProcTime avg = 2,47 µs`
- **Comportamento observado no `com.apple.Music` quando pausado (`TapAutoStart = true`)**:
  - Antes da desconexão do fone Bluetooth, `com.apple.Music` entregou `peakIn = 0.44624` e `0.37588` ao vivo (`nonZeroIn = 100%`, `timeJumps = 0`). Quando o macOS pausou o Música (`runningOut = false`), o sweep de 5 s registrou `callbacks = 0` e `0.0%` CPU — provando que `kAudioAggregateDeviceTapAutoStartKey = true` suspende automaticamente o IOProc enquanto o app alvo está em silêncio/pausado.
- **Descoberta crítica ao vivo sobre reamostragem `Tap (48 kHz)` -> `Saída (96 kHz)` (corrige a hipótese da Parte 1)**:
  - Mesmo após `AudioDeviceStart`, `kAudioTapPropertyFormat`, `kAudioDevicePropertyStreamFormat(ScopeInput)`, `kAudioStreamPropertyVirtualFormat` e `kAudioStreamPropertyPhysicalFormat` continuam reportando `sr = 48000.0 Hz`, enquanto `ScopeOutput` e `NominalSampleRate` reportam `96000.0 Hz`.
  - **Entretanto, nos buffers reais do `IOProc`, o CoreAudio (`HALS_IOContext`) já entrega `inInputData` reamostrado para `96000 Hz`**: `inByteSize = 4096` (`in_frames = 512`) e `outByteSize = 4096` (`out_frames = 512`) a `187,5 callbacks/s` (`96000 / 512`).
  - **Prova por DFT e continuidade de fase (`check_resample.swift`)**: com `tone-gen` gerando `1000,0 Hz` (`amp = 0.001000`, `AVAudioEngine` `44100 Hz` -> `Tap` `48000 Hz` -> `Aggregate` `96000 Hz`), a análise de `52.736 frames` contínuos (cobrindo `103` fronteiras de callback) mediu **`DFT @ 1000 Hz = 0.001000`** (`DFT @ 500 Hz = 0.000001`, `DFT @ 2000 Hz = 0.000001`) e **`maxDelta = max|s[n] - s[n-1]| = 0.000065`** (idêntico ao valor analítico teórico `2π·1000/96000·0.001 = 0.00006545`, zero estalos e zero leitura fora do buffer).
  - **Regra para o BudDock**: **nunca** reamostrar com base em `InputASBD.mSampleRate != OutputASBD.mSampleRate` (isso deslocaria o pitch em 1 oitava!); calcular sempre `in_frames` e `out_frames` por `mDataByteSize` (onde `in_frames == out_frames` opera em cópia/ganho 1:1).

### 3. Probe de 400 ms com `.unmuted` e devolução de som após `.mutedWhenTapped`
- **Probe de `400 ms` com `muteBehavior = .unmuted` no `com.apple.Music` ao vivo**:
  - Execução 1: `callbacks = 74`, `nonZeroIn = 74` (`100%`), `zeroIn = 0`, `peakIn = 0.44624`, `rmsIn = 0.08529`, `timeJumps = 0`.
  - Execução 2: `callbacks = 75`, `nonZeroIn = 75` (`100%`), `zeroIn = 0`, `peakIn = 0.37588`, `rmsIn = 0.05313`, `timeJumps = 0`.
  - Confirma que `400 ms` com `.unmuted` distingue perfeitamente permissão concedida (`~75 callbacks`, `peakIn > 0`) de permissão negada (`callbacks == 0` / `peakIn == 0`) sem cortar o áudio do usuário.
- **Devolução imediata de som ao destruir `.mutedWhenTapped`**:
  - Após `5,0 s` de tap `.mutedWhenTapped` (incluindo `gain = 0.00` mudo), o teardown na ordem `AudioDeviceStop -> AudioDeviceDestroyIOProcID -> AudioHardwareDestroyAggregateDevice -> AudioHardwareDestroyProcessTap` retornou `OSStatus(0)` nas 4 chamadas, manteve `runningOut = true` no processo alvo e um probe `.unmuted` imediato de `400 ms` mediu `callbacks = 75, nonZeroIn = 75, peakIn = 0.01502`.

### 4. Consumo real de CPU (`ps -o %cpu` e `getrusage`) com som ao vivo
- **`ps -p <PID> -o pid,%cpu,rss` amostrado a cada `1,0 s` durante sweeps ativos de `5,0 s` (`96 kHz`, `187,5 callbacks/s`)**:
  - Sweep `com.apple.WebKit.GPU`: **`0.5%`, `0.1%`, `0.0%`, `0.0%`** (`RSS = 16,5–18,6 MB`; `getrusage` acumulado em `5,061 s`: `user = 9,9 ms`, `sys = 12,2 ms`, **`avgCPU = 0,436%`** de 1 core).
  - Sweep `AVAudioEngine` com 2 aggregates simultâneos: **`0.0%`** no `ps` (`RSS = 18,6 MB`; `getrusage` acumulado em `5,069 s`: `user = 13,6 ms`, `sys = 17,7 ms`, **`avgCPU = 0,617%`** de 1 core).
  - Em repouso (`runningOut = false` com `TapAutoStart = true`): **`0.0%`** no `ps` (`callbacks = 0`).
- **Tempo de execução dentro do callback real-time (`IOProc`)**: **`1,22–2,47 µs` médio** (`max 5,17 µs` de `5.333 µs` disponíveis por ciclo = `< 0,05%` do orçamento real-time).

### 5. Limpeza final (`tap-spike cleanup`)
- `tap-spike cleanup` executado ao final: `0 aggregates, 0 taps destruidos` (todos já destruídos nos teardowns normais).
- Verificação global pós-cleanup: apenas os `5` dispositivos físicos do sistema presentes (zero `BudDock-Tap-*`), **`0` taps globais visíveis**, nenhum aplicativo deixado mudo e `git status` do repositório `BudDock` intacto.

### 6. Veredito GO / NO-GO Atualizado Pós-Medição ao Vivo
- **GO confirmado ao vivo** para **volume por app** e **roteamento por app**, incorporando duas regras validadas na prática:
  1. **Não aplicar `AudioConverter` guiado por `ASBD.mSampleRate`**: o Aggregate Device do CoreAudio já entrega `inInputData` reamostrado na taxa nominal de saída (`in_frames == out_frames`, pitch exato e sem estalos); dimensionar o loop exclusivamente por `mDataByteSize`.
  2. **Safari / WebKit (`com.apple.WebKit.GPU`)**: não depender de `CATapDescription.bundleIDs` para o bundle do Safari (mesmo em macOS 26+); incluir explicitamente o `AudioObjectID` de `com.apple.WebKit.GPU` em `CATapDescription(stereoMixdownOfProcesses:)`.
