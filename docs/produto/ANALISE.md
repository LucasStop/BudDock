# Análise de mercado — Hub de áudio e fones para macOS

Data de referência: 2026-11-30 (base: QCYBattery v0.16.0).

## Resumo

O mercado de áudio na barra de menu do macOS é bem servido em duas pontas separadas — mixers/roteadores de som (SoundSource, eqMac, FineTune) e monitores de bateria genéricos ou focados em AirPods (AirBuddy, AirBattery, Batteries) —, mas continua fragmentado para fones Bluetooth de marcas sem app oficial no Mac (QCY, JBL linha consumer, Sony, Bose, Soundcore). Projetos recentes no GitHub (Quietbar, JBLProtocol4, Hushbar) provam demanda real por controle nativo de ANC e bateria sem pegar o celular, mas quase todos são específicos de 1 a 3 modelos e não substituem o controle de som da barra de menu.

A recomendação é posicionar o app como **hub gratuito e open-source de áudio e fones na barra de menu** (saída/volume do macOS + bateria por lado + ANC/modos + automação/Atalhos), trocar o nome para remover a marca "QCY" (risco de marca registrada e escopo estreito) escolhendo entre os finalistas **AuralBar**, **Hearbar** ou **BudDock**, e distribuir via GitHub Releases (`.dmg` notarizado com Developer ID) + tap próprio do Homebrew (`LucasStop/homebrew-tap`) com Sparkle 2, adiando o `homebrew/cask` oficial até atingir a notabilidade exigida (225 estrelas em self-submission).

---

## Concorrentes

### 1. Gerenciadores de fone, bateria Bluetooth e protocolos por marca

| App | O que faz | Preço / Modelo | Open source | Status / Último release | Suporte a fones não-Apple |
|---|---|---|---|---|---|
| **AirBuddy 3** ([site](https://v3.airbuddy.app/)) | Popups estilo iOS, bateria, troca de modos e conexão rápida na barra de menu/widgets | Pago: US$ 20 (licença avulsa) ou via Setapp (US$ 14,99/mês) | Não | Ativo (v3; data exata do último patch não verificado) | Limitado: mostra bateria apenas se o macOS expuser; sem ANC, sem L/R separado e sem controles proprietários |
| **AirBattery** ([GitHub](https://github.com/lihaoyun6/AirBattery)) | Bateria de dispositivos Apple e periféricos Bluetooth na barra de menu, Dock e widgets; Nearcast na LAN | Grátis | Sim (AGPL-3.0) | Ativo (3.002 estrelas; v1.6.3 em 2025-06-10; push em 2025-11-02) | Parcial: lê bateria genérica que o macOS/HID expõe; sem controle de ANC ou recursos do fone |
| **Batteries for Mac** ([site](https://www.fadel.io/batteries)) | Barra de menu e widgets de bateria para Mac, iOS, AirPods e acessórios Bluetooth; alertas | Pago: US$ 8,99 (até 5 Macs, trial 10 dias) ou Setapp | Não | Ativo (v2.3.4; data exata do último release não verificado) | Parcial: apenas bateria se reportada ao macOS; sem controle de ANC/áudio |
| **ToothFairy** ([site](https://c-command.com/toothfairy/)) | Conexão em 1 clique / atalho na barra de menu, indicador de bateria, opção de melhorar qualidade de áudio (evitar HFP) | Pago: US$ 6,99 (site e Mac App Store) | Não | Ativo (versão/data exata do último release não verificado) | Sim para conexão e bateria genérica; sem controles proprietários de ANC, EQ ou gestos |
| **Magic Battery** ([App Store](https://apps.apple.com/us/app/magic-battery/id1240063289?mt=12)) | Barra de menu com bateria e estimativa de autonomia para periféricos Bluetooth e fones | Pago: US$ 2,99 (Mac App Store) | Não | Ativo (data exata do último release não verificado) | Parcial: apenas leitura de bateria exposta ao sistema; sem ANC ou controle de saída |
| **Quietbar** ([GitHub](https://github.com/StudioKeys/Quietbar)) | Barra de menu nativa para ANC, Transparência, EQ e bateria de fones Bluetooth via protocolo reverso | Grátis | Sim (MIT) | Recente / inicial (1 estrela; v0.1.3 em 2026-11-21) | Sim, focado em CMF Headphone Pro, JBL Live 770NC e moto buds+; sem controle de volume/saída do macOS |
| **JBLProtocol4** ([GitHub](https://github.com/NeoHBz/JBLProtocol4)) | Barra de menu macOS para ANC, Ambient Aware, EQ e bateria de fones JBL (ex.: Tune 780NC) via BLE | Grátis | Sim (MIT) | Recente / inicial (2 estrelas; v0.2.0 em 2026-10-24) | Apenas JBL suportados; sem hub de áudio do macOS |
| **GalaxyBudsClient** ([GitHub](https://github.com/timschneeb/GalaxyBudsClient)) | Cliente desktop completo (bateria L/R/estojo, ANC, EQ, toques) para linha Samsung Galaxy Buds | Grátis | Sim (GPL-3.0) | Ativo (5.410 estrelas; v5.2.1 em 2026-06-07; push em 2026-11-29) | Apenas Samsung Galaxy Buds |
| **SonyHeadphonesClient** ([GitHub](https://github.com/mos9527/SonyHeadphonesClient)) | Cliente desktop multiplataforma para ANC, Ambient Sound e bateria de fones Sony | Grátis | Sim (MIT) | Ativo (358 estrelas; v1.4.4 em 2025-09-27; push em 2026-11-28) | Apenas Sony (e existem forks macOS como SonyBridge) |
| **Bluetooth Battery Monitor** ([site](https://www.bluetoothgoodies.com/)) | Monitor de bateria na bandeja com protocolos proprietários | Pago (Windows; preço exato não verificado) | Não | Ativo (apenas Windows 10/11) | Não existe versão macOS |
| **Podsix / MaBatt** | Não encontrei app ativo relevante para macOS com esses nomes exatos nas buscas web e GitHub | Não encontrei | Não encontrei | Não encontrei | Não encontrei |

### 2. Controle de som e saída de áudio na barra de menu do macOS

| App | O que faz | Preço / Modelo | Open source | Status / Último release | Suporte a fones não-Apple |
|---|---|---|---|---|---|
| **SoundSource 6** ([site](https://rogueamoeba.com/soundsource/)) | Controle de saída/entrada, volume por app, EQ, efeitos AudioUnit e boost na barra de menu | Pago: US$ 49 (upgrade US$ 25); trial com ruído | Não | Ativo (v6; macOS Sequoia+; data exata do último patch não verificado) | Controla saída e EQ no Mac; não lê bateria por lado nem controla ANC/firmware do fone |
| **Sound Control 3** ([site](https://staticz.com/soundcontrol/)) | Volume por app, EQ por dispositivo, troca de saída e atalhos na barra de menu | Pago: US$ 30 direto (ou assinatura US$ 1,99/mês ou US$ 14,99/ano na App Store) | Não | Ativo (v3; data exata do último patch não verificado) | Mesmo que acima: foco em áudio do sistema, sem controle proprietário de fone |
| **eqMac** ([site](https://eqmac.app/) / [GitHub](https://github.com/bitgapp/eqMac)) | EQ de sistema (3/10 bandas grátis; paramétrico e volume por app no Pro), boost e AutoEQ | Freemium (básico grátis; Pro pago via assinatura/lifetime — valor atual não verificado) | Parcial (repo público Apache-2.0 defasado; releases atuais em fork privado) | Ativo (6.842 estrelas; tag v1.9.2 em 2026-09-19) | Apenas EQ no software; sem bateria ou ANC do fone |
| **FineTune** ([GitHub](https://github.com/ronitsingh10/FineTune)) | Alternativa open-source ao SoundSource: volume por app, roteamento multi-saída e EQ na barra de menu | Grátis | Sim (GPL-3.0) | Muito ativo (10.325 estrelas; v1.9.0 em 2026-07-09) | Apenas roteamento/EQ no Mac; sem bateria ou protocolo de fone |
| **Background Music** ([GitHub](https://github.com/kyleneideck/BackgroundMusic)) | Volume por app, pausa automática de música e gravação de áudio do sistema via driver virtual | Grátis | Sim (GPL-2.0) | Ativo (19.415 estrelas; v0.5.0 em 2026-06-10) | Não lida com recursos específicos de fones Bluetooth |
| **SwitchAudioSource** ([GitHub](https://github.com/deweller/switchaudio-osx)) | Utilitário CLI para listar e trocar dispositivos de entrada/saída de áudio (usado em scripts/automação) | Grátis | Sim (licença customizada / `NOASSERTION` no GitHub) | Manutenção esporádica (1.459 estrelas; v1.2.2 no Homebrew; último push em 2024-07-07) | Genérico (apenas troca de dispositivo CoreAudio) |

### 3. Apps oficiais de fabricantes no macOS e recursos nativos do sistema

| Fabricante / Plataforma | App oficial para macOS? | O que entrega no Mac |
|---|---|---|
| **QCY** ([App Store iOS](https://apps.apple.com/br/app/qcy/id1506118956)) | Não (apenas iOS/Android; não suportado oficialmente em macOS) | Nada nativo no Mac; controles de ANC, gestos e EQ exigem o celular |
| **JBL** ([QuantumENGINE](https://support.jbl.com/gb/en/howto/jbl-quantum-engine-for-macos-emea/000040116.html) / [JBL Headphones iOS](https://apps.apple.com/py/app/jbl-headphones/id1053136947?l=en-GB&platform=mac)) | Apenas para linha gamer Quantum (`JBL QuantumENGINE`). **Não** para linhas consumer (Tune, Live, Tour) | Linha Tune/Live/Tour depende integralmente do app móvel |
| **Sony** ([Sound Connect](https://electronics.sony.com/sound-connect-app)) | Não (apenas iOS/Android) | Sem app desktop oficial; comunidade mantém projetos reversos |
| **Bose** ([App Store iOS](https://apps.apple.com/us/app/bose/id1364986984)) | Não (apenas iOS/Android) | Sem app desktop oficial; comunidade mantém ferramentas como QuietDeck |
| **Soundcore / Anker** ([App Store iOS](https://apps.apple.com/br/app/anker-soundcore/id1331876603?l=en-GB&platform=mac)) | Não (apenas iOS/Android; portal web restrito a linha enterprise) | Sem app desktop oficial; comunidade cria utilitários próprios |
| **macOS nativo** (Central de Controle — Som e Bluetooth) | Nativo do sistema | Troca de saída e volume geral; bateria L/R/estojo e controle de ANC/Transparência **apenas para AirPods e Beats**. Para fones de terceiros, mostra no máximo uma porcentagem única (muitas vezes travada ou ausente) e zero controle de ANC/modos. |

---

## Lacuna e demanda

### O que ninguém cobre bem
1. **Unificação de som do Mac + fone não-Apple no mesmo item da barra de menu:** quem usa SoundSource/FineTune continua sem bateria real por lado e sem botão de ANC; quem usa utilitários de protocolo reverso (Quietbar, JBLProtocol4, GalaxyBudsClient) ganha mais um ícone na barra de menu que fica inútil quando o fone está guardado.
2. **Protocolos de marcas populares de custo-benefício (QCY, JBL Tune/Flex):** nenhuma grande fabricante de fones consumer oferece app oficial para macOS. O macOS frequentemente reporta bateria travada em 100% ou um valor agregado impreciso para fones TWS de terceiros, e não expõe ANC, modo transparência, modo jogo ou remapeamento de toques.
3. **Automação nativa de macOS ligada ao fone:** troca automática de ANC em chamadas (monitorando microfone em uso), Filtros de Foco, App Intents (Atalhos) e ANC adaptativo por ruído ambiente praticamente não existem em concorrentes open-source para fones não-Apple.

### Evidências de demanda
- **JBL no Mac (ANC e bateria travada):** usuários no `r/JBL` relatam bateria travada em 100% no macOS ([r/JBL — battery status stuck at 100%](https://www.reddit.com/r/JBL/comments/1kpo237/jbl_770nc_battery_status_keep_showing_100_even/)) e celebram/constroem utilitários de barra de menu para controlar ANC e Ambient Aware sem depender do celular ([r/JBL — control ANC and Ambient Aware on Mac](https://www.reddit.com/r/JBL/comments/1xfa4jg/control_anc_and_ambient_aware_on_jbl_headphones/)).
- **Fones Bluetooth genéricos sem bateria no macOS:** discussões recorrentes em `r/MacOS` pedindo forma simples de ver porcentagem de bateria de fones Bluetooth na barra de menu ([r/MacOS — battery percentage on menu bar](https://www.reddit.com/r/MacOS/comments/1ocr36t/is_there_an_easy_way_to_see_battery_percentage_on/)).
- **Demanda validada em outras marcas sem app Mac:** projetos comunitários para Samsung ([r/galaxybuds — Mac app Samsung never made](https://www.reddit.com/r/galaxybuds/comments/1tn8rik/i_built_the_mac_app_samsung_never_made_battery/)), Soundcore ([r/soundcore — free open-source macOS app](https://www.reddit.com/r/soundcore/comments/1y09o49/a_free_opensource_macos_app_for_soundcore/)) e Nothing/CMF (`aaditagrawal/hushbar`, `StudioKeys/Quietbar`) surgiram de forma independente em 2025–2026 com a mesma dor central.
- **Volume de interesse em áudio nativo open-source:** `ronitsingh10/FineTune` alcançou mais de 10 mil estrelas no GitHub em 2026, e `lihaoyun6/AirBattery` ultrapassou 3 mil estrelas, mostrando forte apetite por utilitários nativos, gratuitos e leves na barra de menu.

---

## Público e proposta

**Público:** usuários de Mac (especialmente devs e profissionais em chamadas diárias) que usam fones Bluetooth não-Apple (QCY, JBL e demais fones TWS) e querem substituir o ícone nativo de som por um controle único, sem pagar assinatura nem pegar o celular para mexer no ANC.
**Proposta de valor:** um hub de áudio nativo e gratuito na barra de menu do macOS que unifica volume e troca de saída do sistema com controle real de fones Bluetooth (bateria por lado, ANC, modos, gestos e automações via Atalhos/Foco/chamadas).
**Onde ganha:** entrega experiência "estilo AirPods" (bateria L/R, ANC, automação) para fones ignorados pela Apple e pelas fabricantes, em um único item de barra de menu leve (sem driver virtual invasivo).
**Onde perde:** não faz mixer de volume por aplicativo nem EQ de sistema por driver virtual (território de SoundSource, eqMac e FineTune), e suporte profundo a novos modelos de fone depende de engenharia reversa de cada protocolo BLE/RFCOMM — sem garantia de cobertura universal de fábrica.

---

## Nomes

Critérios de verificação executados em 2026-11-30:
- **Colisão web/Mac/áudio:** verificado via busca web.
- **GitHub (usuário/org e repositórios):** verificado via API oficial do GitHub (`gh api users/<nome>` e `gh api search/repositories?q=<nome>+in:name`).
- **Domínios `.app` e `.com`:** verificado via RDAP oficial (`pubapi.registry.google/rdap/domain/<nome>.app` e `rdap.verisign.com/com/v1/domain/<nome>.com`). HTTP 404 indica não registrado no RDAP (provavelmente disponível; confirmação definitiva apenas no registrador na compra); HTTP 200 indica ocupado. Busca formal em bases de marcas (INPI/USPTO) **não foi feita** ("não verificado").

| Candidato | Ideia / Significado | Colisão áudio/Mac (web) | GitHub user/org e repos | `.app` (RDAP) | `.com` (RDAP) | Status da verificação |
|---|---|---|---|---|---|---|
| **AuralBar** | Auditivo + barra de menu | Sem colisão encontrada | Org livre; 0 repos | Provável livre (404) | Provável livre (404) | Verificado (web, GitHub, RDAP); marca INPI/USPTO não verificado |
| **Hearbar** | Ouvir + barra de menu | Sem colisão encontrada | Org livre; 0 repos | Provável livre (404) | Ocupado (200) | Verificado (web, GitHub, RDAP); marca INPI/USPTO não verificado |
| **BudDock** | Hub/dock de fones TWS | Sem colisão encontrada | Org livre; 0 repos | Provável livre (404) | Ocupado (200) | Verificado (web, GitHub, RDAP); marca INPI/USPTO não verificado |
| **LobeBar** | Lóbulo da orelha + barra | Sem colisão em áudio/Mac | Org livre; 1 repo não relacionado (voluntários em bar) | Provável livre (404) | Provável livre (404) | Verificado (web, GitHub, RDAP); marca INPI/USPTO não verificado |
| **HushDock** | Silêncio (ANC) + dock | Sem colisão em áudio/Mac | Org livre; 2 repos sem descrição | Provável livre (404) | Ocupado (200) | Verificado (web, GitHub, RDAP); marca INPI/USPTO não verificado |
| **SonaBar** | Som + barra | Colisão leve: app Windows speech-to-text (`silasnetwin/SonaBar`) | Org livre; 3 repos | Provável livre (404) | Ocupado (200) | Verificado (web, GitHub, RDAP); marca INPI/USPTO não verificado |
| **Sourdine** | Surdina (abafador de som) | Colisão leve: módulo de app de áudio (`VoxTape`) | Org ocupada (`github.com/Sourdine`); 5 repos | Ocupado (200) | Ocupado (200) | Verificado (web, GitHub, RDAP); marca INPI/USPTO não verificado |
| **EarBar** | Fone + barra | **Colisão direta:** 2 apps macOS de barra de menu para fones (`j0di3x/EarBar` e `diovaniomota/earbar`) | Org livre; 2 repos concorrentes diretos | Provável livre (404) | Ocupado (200) | Verificado (web, GitHub, RDAP) — **descartar** |
| **Hushbar** | Silêncio + barra | **Colisão direta:** 2 apps macOS de barra de menu (`aaditagrawal/hushbar` para fones Nothing/CMF e `ogulcanhq/hushbar` mixer de volume) | Org livre; 5 repos (2 concorrentes diretos) | Ocupado (200) | Ocupado (200) | Verificado (web, GitHub, RDAP) — **descartar** |
| **Pinna** | Pavilhão auricular | **Colisão direta:** app macOS de barra de menu de áudio/reuniões ([getpinna.app](https://getpinna.app/)) | Org ocupada (`github.com/pinna`); 3.813 repos | Ocupado (200) | Ocupado (200) | Verificado (web, GitHub, RDAP) — **descartar** |

### 3 finalistas recomendados
1. **AuralBar** (recomendação principal): transmite áudio + barra de menu sem prender o app a "earbuds" (cobre caixas de som, headsets over-ear e saídas do Mac), tem 0 colisões no GitHub/web e tanto `auralbar.app` quanto `auralbar.com` retornaram 404 no RDAP.
2. **Hearbar**: mais curto, imediato e fácil de soletrar; 0 repositórios no GitHub e `hearbar.app` retornou 404 no RDAP (ponto fraco: `hearbar.com` já está registrado).
3. **BudDock**: excelente se o posicionamento pender mais para "hub de fones TWS" do que para controle geral de som; 0 repositórios no GitHub e `buddock.app` retornou 404 no RDAP (ponto fraco: `buddock.com` ocupado e menos natural quando não há fone conectado).

*Observação técnica:* ao renomear o produto e o repositório, manter o bundle identifier (`com.lucasstop.QCYBattery` ou planejar migração consciente) exige cuidado porque trocar o bundle id faz o macOS pedir novamente a permissão de Bluetooth e TCC para usuários existentes.

---

## Distribuição grátis

### Passos e custos reais
1. **Apple Developer Program:** **US$ 99/ano** ([Apple Developer Program](https://developer.apple.com/programs/)). Obrigatório para gerar o certificado **Developer ID Application** e usar o serviço de notarização da Apple. Sem isso, o Gatekeeper do macOS bloqueia o app para terceiros.
2. **Assinatura + Hardened Runtime + Notarização (`notarytool`):**
   - Compilar com `Developer ID Application`, Hardened Runtime (`ENABLE_HARDENED_RUNTIME: YES`, já ativo no projeto) e timestamp seguro ([Notarizing macOS Software](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)).
   - Submeter via `xcrun notarytool submit <arquivo> --keychain-profile <perfil> --wait` (substitui o antigo `altool`) e grampear o ticket com `xcrun stapler staple <arquivo>` para verificação offline.
   - Pode rodar no GitHub Actions usando secrets (certificado `.p12` em base64 + credenciais da App Store Connect API Key).
3. **Formato de entrega (DMG vs ZIP):**
   - **DMG (`.dmg`):** melhor experiência de primeira instalação no Mac (arrastar para `Applications`), aceita `stapler` diretamente e pode ser reutilizado como artefato único tanto no GitHub Releases quanto no Sparkle 2 ([Sparkle](https://sparkle-project.org/)).
   - **ZIP (`.zip` via `ditto`):** menor e sem montagem de imagem em disco, ideal se quiser otimizar updates do Sparkle; porém obriga a gerar dois artefatos se o site oferecer DMG. Recomendação pragmática: **começar com um único `.dmg` notarizado** para download e Sparkle 2 (ou `.zip` apenas se o tamanho/velocidade virar problema).
4. **Atualização automática (Sparkle 2):** gratuito (licença MIT, [sparkle-project.org](https://sparkle-project.org/)). Exige assinar o artefato final com EdDSA (`sign_update`) e publicar um `appcast.xml` (pode ser hospedado de graça no GitHub Pages ou junto aos GitHub Releases).
5. **Homebrew Cask:**
   - **Tap próprio (`LucasStop/homebrew-tap`):** gratuito, imediato, sem barreira de entrada (`brew install --cask lucasstop/tap/<nome>`).
   - **Repositório oficial `homebrew/cask`:** exige critérios rígidos de **notabilidade** ([Acceptable Casks](https://docs.brew.sh/Acceptable-Casks)): para **self-submission** (autor do repo), o projeto precisa de pelo menos **225 estrelas, 90 forks ou 90 watchers** no GitHub (para submissão de terceiros: 75 estrelas, 30 forks ou 30 watchers), além de binário assinado e notarizado, `livecheck` funcional e stanza `zap`.

### Custos recorrentes mínimos
- Apple Developer Program: **US$ 99/ano** (obrigatório para distribuição sem atrito).
- Domínio `.app` (opcional): custo típico de registro anual (valor exato varia por registrador; não verificado).
- Hospedagem de binários, site e `appcast.xml`: **US$ 0** usando GitHub Releases + GitHub Pages.

### O que dá para adiar
- **Mac App Store:** incompatível com o motor de macros fora do App Sandbox (`docs/adr/0001-sair-do-app-sandbox.md`) e com qualquer leitura futura de API privada de bateria HFP; manter adiado.
- **`homebrew/cask` oficial:** adiar até bater a notabilidade; lançar desde o dia 1 com tap próprio.
- **Domínio dedicado e landing page elaborada:** dá para lançar no GitHub + README polido e registrar o domínio apenas quando o nome definitivo estiver batido.
- **Sparkle 2:** recomendável entrar cedo (v1.0 pública), mas a primeira prévia fechada pode sair só com GitHub Releases + tap Homebrew.

---

## Riscos

1. **Bateria genérica via HFP sem API pública no macOS:** o macOS não oferece API pública (nem em `CoreBluetooth` nem em `AppKit`) para consultar a bateria de fones Bluetooth Classic/HFP de terceiros. Ler isso exige recorrer a APIs privadas (`IOBluetooth`/daemons internos), consulta a `IORegistry` (que funciona bem para HID, não para todos os fones HFP) ou parsing de `system_profiler SPBluetoothDataType` (lento e sujeito a throttling). Isso impede publicação na Mac App Store (Guideline 2.5.1) e cria fragilidade a cada atualização anual do macOS.
2. **Mudanças do macOS (Bluetooth, áudio e TCC):** o projeto já depende de `CoreBluetooth`, `CoreAudio`, `MPRemoteCommandCenter` / `CGEventTap` (para macros via mídia de sacrifício) e `AVAudioEngine` (ANC por ruído). Atualizações recentes do macOS (Sequoia e posteriores) endureceram permissões TCC e refatoraram `bluetoothd`/`mediaremoted`, o que pode quebrar captura de mídia ou reconexão BLE sem aviso prévio.
3. **Propriedade intelectual e marcas registradas de terceiros:** manter "QCY" no nome do app ou usar "JBL" no título gera risco de contestação de marca registrada (implica afiliação oficial). Pela doutrina de *nominative fair use* (referência jurídica dos EUA, padrão prático adotado por projetos open-source), usar nomes de marcas apenas em texto simples na lista de compatibilidade ("compatível com QCY MeloBuds Pro e JBL Tune 230NC"), sem logos/ícones oficiais e com aviso explícito de projeto independente/não afiliado, minimiza drasticamente o risco. *Nota: isto é referência prática de mercado, não aconselhamento jurídico.*
4. **Custo de manutenção de múltiplos protocolos reversos:** cada família de fone (QCY, JBL Tune 230NC, JBL Tune Flex) tem quirks de firmware e protocolo não documentado. Abrir promessa de "suporte a qualquer fone" sem deixar claro o que é protocolo completo (ANC/L-R) vs genérico (só áudio do Mac / bateria básica) gera enxurrada de issues impossíveis de testar sem o hardware físico.
5. **Licença open-source:** licenças permissivas (MIT / Apache 2.0) facilitam adoção e contribuição (como `Quietbar` e `JBLProtocol4`), mas permitem forks fechados/pagos; copyleft (GPL-3.0 como `FineTune` ou AGPL-3.0 como `AirBattery`) protege contra apropriação fechada, mas exige atenção à compatibilidade com dependências e com o `QCYKit`. Apache 2.0 tem a vantagem extra de explicitar que não concede direitos sobre marcas registradas.

---

## Fontes

Todas as URLs abaixo foram acessadas e verificadas em **2026-11-30**:

- AirBuddy 3: https://v3.airbuddy.app/
- AirBattery (GitHub): https://github.com/lihaoyun6/AirBattery
- Batteries for Mac: https://www.fadel.io/batteries
- ToothFairy: https://c-command.com/toothfairy/
- Magic Battery (Mac App Store): https://apps.apple.com/us/app/magic-battery/id1240063289?mt=12
- Bluetooth Battery Monitor (Windows): https://www.bluetoothgoodies.com/
- Quietbar (GitHub): https://github.com/StudioKeys/Quietbar
- Hushbar (GitHub): https://github.com/aaditagrawal/hushbar
- JBLProtocol4 (GitHub): https://github.com/NeoHBz/JBLProtocol4
- GalaxyBudsClient (GitHub): https://github.com/timschneeb/GalaxyBudsClient
- SonyHeadphonesClient (GitHub): https://github.com/mos9527/SonyHeadphonesClient
- SoundSource 6: https://rogueamoeba.com/soundsource/
- Sound Control 3: https://staticz.com/soundcontrol/
- eqMac (site e GitHub): https://eqmac.app/ e https://github.com/bitgapp/eqMac
- FineTune (GitHub): https://github.com/ronitsingh10/FineTune
- Background Music (GitHub): https://github.com/kyleneideck/BackgroundMusic
- SwitchAudioSource (GitHub): https://github.com/deweller/switchaudio-osx
- QCY App (iOS App Store): https://apps.apple.com/br/app/qcy/id1506118956
- JBL QuantumENGINE para macOS: https://support.jbl.com/gb/en/howto/jbl-quantum-engine-for-macos-emea/000040116.html
- JBL Headphones App (iOS App Store): https://apps.apple.com/py/app/jbl-headphones/id1053136947?l=en-GB&platform=mac
- Sony Sound Connect: https://electronics.sony.com/sound-connect-app
- Bose App (iOS App Store): https://apps.apple.com/us/app/bose/id1364986984
- Soundcore App (iOS App Store): https://apps.apple.com/br/app/anker-soundcore/id1331876603?l=en-GB&platform=mac
- Demanda — r/JBL (ANC/Ambient no Mac): https://www.reddit.com/r/JBL/comments/1xfa4jg/control_anc_and_ambient_aware_on_jbl_headphones/
- Demanda — r/JBL (bateria travada em 100%): https://www.reddit.com/r/JBL/comments/1kpo237/jbl_770nc_battery_status_keep_showing_100_even/
- Demanda — r/MacOS (bateria de fone na barra de menu): https://www.reddit.com/r/MacOS/comments/1ocr36t/is_there_an_easy_way_to_see_battery_percentage_on/
- Demanda — r/galaxybuds (app Mac): https://www.reddit.com/r/galaxybuds/comments/1tn8rik/i_built_the_mac_app_samsung_never_made_battery/
- Demanda — r/soundcore (app Mac): https://www.reddit.com/r/soundcore/comments/1y09o49/a_free_opensource_macos_app_for_soundcore/
- Colisão Pinna: https://getpinna.app/
- Apple Developer Program: https://developer.apple.com/programs/
- Notarização macOS (Apple Docs): https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution
- Sparkle Framework: https://sparkle-project.org/
- Homebrew Acceptable Casks: https://docs.brew.sh/Acceptable-Casks
