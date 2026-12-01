# Changelog

Formato [Keep a Changelog](https://keepachangelog.com/pt-BR/1.1.0/), em português, uma seção por versão publicada. Cada PR `feat` ou `fix` traz a própria seção, com o que mudou e por quê; os demais tipos não entram. Seções: Adicionado, Alterado, Corrigido, Removido.

## 0.23.0 - 2026-12-01

### Alterado

- O popover da barra de menu passa a ter três abas, Som, Apps e Fones, em vez de empilhar tudo. Com Som, Apps e o cartão do fone juntos o popover ficava longo e cortava conteúdo; agora cada aba mostra só o seu.
- A aba escolhida é lembrada entre aberturas. Fones fica desativada sem fone conectado, e um valor guardado que não existe mais cai em Som.
- A seção Apps ocupa a aba inteira, sempre aberta e sem chevron.

## 0.22.1 - 2026-12-01

### Corrigido

- A seção Apps aparecia vazia quando havia mais de 6 apps abertos: a lista rolável usava só `maxHeight` e o popover, que dimensiona pelo conteúdo, a colapsava a zero. Agora ela tem altura fixa quando rola, e a regra tem teste para não voltar.

## 0.22.0 - 2026-12-01

### Adicionado

- A seção Apps passa a listar também os apps abertos que podem tocar (grupo "Abertos", esmaecido), abaixo dos que estão tocando agora. Antes só aparecia o app que já estava emitindo áudio, então não dava para ajustar um app antes de ele tocar nem enxergar o que estava aberto.
- O ajuste de um app parado fica guardado e vale assim que ele começar a tocar; o tap só é criado quando há som, para não passar áudio à toa pelo BudDock.
- A lista rola a partir de 6 linhas para não esticar o popover.

## 0.21.0 - 2026-11-30

### Adicionado

- Seção Apps no popover da barra de menu: volume de 0 a 200% e mudo por app que está tocando, com limitador suave no boost e "Restaurar tudo". Antes só existia o volume do sistema, então um app alto demais obrigava a baixar tudo.
- Um process tap por app (`.mutedWhenTapped` num aggregate privado `BudDock-Tap-*`), criado só quando o ajuste foge de 100%, para apps sem ajuste não passarem pelo BudDock.
- Probe de 400 ms sem mutar para detectar a permissão de Gravação de Áudio do Sistema, que não tem API de consulta: sem ela nenhum app fica mudo e o popover explica o que fazer.
- Limpeza de taps e aggregates órfãos no launch e no término, para um `kill -9` não deixar app mudo.
- Apps com áudio próprio (FaceTime, Zoom, Teams, DAWs) ficam em Ignorados por padrão, porque distorcem sob tap.
- Helpers (Chrome, Safari pelo `com.apple.WebKit.GPU`) resolvidos ao app dono, para o slider controlar o processo certo.

## 0.20.1 - 2026-11-30

### Corrigido

- Um JBL desligado ou desconectado do Mac continuava na barra de menu e no popover por até 5 minutos, porque o anúncio BLE some devagar e a leitura só expira nesse prazo. Agora ele só conta como conectado enquanto a saída de áudio dele existe no sistema. O cartão também dizia "Tocando" com a saída padrão no MacBook (caía no primeiro fone conectado); agora só marca o fone cuja saída é a padrão.

## 0.20.0 - 2026-11-30

### Adicionado

- A janela principal passa a seguir o fone que está tocando: com um JBL, a aba Status mostra o nome e os anéis de esquerdo, direito e estojo (ou um aviso enquanto o fone ainda não anunciou a bateria) e só sobram Status e Ajustes, porque Som, Toques e Automação são do QCY. Antes ela mostrava o MeloBuds Pro desconectado mesmo com o JBL tocando. O título da janela agora é "BudDock".

### Alterado

- No popover da barra de menu cada fone conectado tem um cartão e só o que toca fica aberto, marcado "Tocando"; os outros ficam recolhidos em uma linha com a bateria resumida e abrem ao clicar. O ANC passou para dentro do cartão do QCY, e o popover aparece também quando só há JBL conectado (antes exigia o QCY).

## 0.19.0 - 2026-11-30

### Adicionado

- Bateria dos fones JBL Tune Flex e Tune 230NC TWS na barra de menu e no popover, com esquerdo, direito e estojo (o estojo só no popover), bolt ao carregar e alerta em 20% e 10% por componente. Esses fones não expõem bateria por Bluetooth clássico nem por Battery Service padrão, mas anunciam um canal BLE proprietário mesmo ligados ao Mac; o app lê esse canal sem tocar no áudio e só escreve duas mensagens de leitura. O nível expira em 5 minutos e é refeito a cada 2, porque o anúncio BLE é intermitente. "Mostrar bateria na barra de menu" também vale para o JBL. O formato do quadro e o que foi medido estão em `docs/produto/JBL.md`; o 230NC segue a documentação pública e é conferido com o fone.

### Alterado

- O rótulo da barra de menu não inclui mais o estojo, para a largura do item continuar fixa com fones de três componentes.

## 0.18.0 - 2026-11-30

### Adicionado

- Opção "Mostrar bateria na barra de menu" nos Ajustes (ligada por padrão). Desligada, o item da barra mostra só o ícone de saída, sem porcentagem nem raio de carga, para quem usa o BudDock como hub de som ou prefere a barra limpa. Fica desabilitada enquanto o item da barra de menu está desligado, porque não há o que esconder.

## 0.17.0 - 2026-11-30

### Alterado

- O app passa a se chamar BudDock (bundle id `com.lucasstop.BudDock`). O nome neutro acompanha a direção de hub de áudio para vários fones, com o QCY MeloBuds Pro como primeiro suportado, e o id muda agora, antes de qualquer distribuição pública, porque depois trocar custa permissões de todo mundo. Pasta, scheme, repositório, textos e docs seguem o novo nome; tipos `QCY*` e chaves `qcy.*` ficam, são do driver do fone.

### Adicionado

- Migração do QCYBattery: no primeiro launch o BudDock copia as preferências e o `macros.json` do app antigo, sem apagar nada dele. O macOS não migra permissões, então é preciso conceder de novo Bluetooth, microfone, Automação, Acessibilidade e notificações, refazer o filtro de Foco e as ações de Atalhos, e remover o QCYBattery antigo do login e de `~/Applications`.

## 0.16.0 - 2026-11-30

### Adicionado

- Som do sistema na barra de menu: volume, mudo e lista de saídas de áudio no popover, como o painel Som do macOS. O app vira um hub de áudio e o item fica sempre visível, com só o alto-falante quando não há fone conectado; com o fone, o popover empilha Som no topo e bateria e ANC abaixo.
- O ícone da barra segue a saída padrão: fone quando o som sai por Bluetooth, alto-falante preenchido nas demais, com o risco do mudo animado como no ícone nativo e largura fixa para não empurrar os vizinhos da barra.

### Alterado

- O ícone volta a depender só da preferência de barra de menu, desfazendo a regra da 0.15.1 de sumir sem fone: sem fone ele agora é o controle de som, que continua útil.

## 0.15.1 - 2026-11-30

### Corrigido

- Ícone da barra de menu agora some sem fone também com o Dock desligado. A 0.15.0 o mantinha nesse caso, que é o uso real, então ele nunca sumia. O item passa a seguir a conexão por um `ObservableObject`, porque o SwiftUI não observa o `get` do Binding de `isInserted`.

## 0.15.0 - 2026-11-30

### Adicionado

- Ícone da barra de menu some enquanto nenhuma parte do fone está conectada. Antes ele ficava parado na barra sem função. Com o Dock desligado o ícone continua visível, senão o app ficaria sem nenhuma interface.

## 0.14.1 - 2026-11-29

### Corrigido

- O app fechava logo ao abrir com o ANC automático por ruído ligado. O callback do microfone roda na thread de áudio, mas o closure herdava o isolamento da thread principal e o Swift 6 abortava o app; agora o tap é criado fora desse isolamento e um teste de regressão o chama fora da thread principal. Quem ficou com o app caindo ao abrir volta a usá-lo ao atualizar.

## 0.14.0 - 2026-11-29

### Adicionado

- A janela ganhou a aba Automação (T20), entre Toques e Ajustes, com as Regras de ANC por contexto e o ANC automático por ruído. A aba Ajustes tinha ficado grande demais depois da 0.13.0 e agora cabe na janela sem rolar, com Fone, App e atalho e Alertas de bateria.

### Corrigido

- A sensibilidade do ANC automático mostrava a chave crua `qcy.ambient.sensitivity.2` em vez de Baixa, Média ou Alta, e as legendas longas (como a do switch do ANC automático) saíam cortadas com reticências; agora quebram em mais de uma linha.

## 0.13.0 - 2026-11-29

### Adicionado

- A aba Ajustes ganhou a seção "ANC automático por ruído" (T19): com o switch ligado, o app mede o ruído ao redor com o microfone do Mac e troca o submodo de ANC por faixa (Silêncio, Moderado, Alto), com submodo e nível editáveis, sensibilidade e tempo de espera entre trocas. O fone não reporta nível de ruído e o roteiro de teste de ouvido é trabalhoso, então os padrões (Interno 2, Transporte 2, Ruidoso 3) são uma estimativa que se ajusta ao uso. Só o nível (RMS) é lido, nada é gravado; o app só age com o ANC ligado, pausa em chamada e pede a permissão de microfone na primeira vez que o switch é ligado.
- Documentado em `docs/ANC-ouvido.md` o roteiro de ouvido que continua útil para calibrar os padrões.

## 0.12.0 - 2026-11-28

### Adicionado

- O popover da barra de menu agora traz os controles completos de cancelamento de ruído e transparência (T18): carrossel horizontal com os 5 submodos de ANC (3 visíveis e rolagem suave centralizando o ativo), slider discreto de intensidade em 3 níveis nos submodos elegíveis, nível de transparência de 1 a 6 e switch de Voz reforçada. Assim dá para ajustar o ambiente direto pela barra de menu sem precisar abrir a janela principal.

## 0.11.0 - 2026-11-28

### Adicionado

- A aba Status agora expõe os 5 submodos de cancelamento ativo de ruído medidos no protocolo `0x17` (Adaptativo, Interno, Transporte, Ruidoso e Antivento), com slider discreto de intensidade em 3 níveis (Baixo, Médio, Alto) para os submodos elegíveis e slider de 6 níveis na Transparência. Antes o app só alternava entre os três modos principais e enviava uma cena fixa de ANC, exigindo abrir o app do celular para escolher o ambiente ou a profundidade.
- Ao alternar entre ANC, Normal e Transparência (na janela, no popover ou pelo atalho global), o app preserva o último submodo/intensidade de ANC e o último estado da Transparência em vez de sobrescrever sempre com o padrão.

### Alterado

- O controle "Voz reforçada" saiu da aba Som e passou para o bloco de Transparência na aba Status, reunindo todos os ajustes de cancelamento de ruído e transparência no mesmo lugar e evitando controles duplicados.

## 0.10.4 - 2026-11-26

### Corrigido

- O ícone do fone com o selo de Bluetooth volta a aparecer na barra de menu, no popover e no cabeçalho da janela; desconectado, os três mostram o fone simples. O símbolo próprio do catálogo saía em branco: nas telas ele precisa de fonte explícita, e o rótulo da barra de menu descarta símbolos do catálogo, por isso o app o rasteriza em uma imagem template.

## 0.10.3 - 2026-11-26

### Corrigido

- O app volta a achar o fone sozinho: desconectado, reinicia a busca a cada 10 s, sem mexer na tela. Antes era preciso abrir o popover e clicar em "Procurar de novo", porque o scan do Bluetooth não reporta de novo um fone já visto e o link que o macOS mantém aberto não anuncia.

## 0.10.2 - 2026-11-25

### Corrigido

- A barra de menu lista só os fones com leitura ("L 95%", "R 80%" ou os dois) e mostra só o ícone de fone quando não há conexão. Antes aparecia "R —" ou "L — · R —", ruído num item estreito. O resumo de bateria dos Atalhos mantém o texto completo.

## 0.10.1 - 2026-11-25

### Corrigido

- Com "Mostrar na barra de menu" ligado, Cmd+Q e fechar a janela não encerram mais o app: só fecham as janelas e o ícone da barra de menu continua ativo, como a configuração promete. "Encerrar" no popover, e Cmd+Q com a barra de menu desligada, encerram de verdade.

## 0.10.0 - 2026-11-25

### Adicionado

- Atalho global que cicla o ANC (ANC, Transparência, Normal) de qualquer app, gravado na aba Ajustes; usa o registro de atalho do sistema, que não pede permissão extra. Trocar de cena sem pegar o fone na mão era o pedido mais direto do US-10.
- Regra de ANC por contexto: com o microfone em uso (chamada), o app aplica a cena escolhida, por padrão Transparência, e ao terminar volta à cena de antes, a menos que você tenha trocado o ANC à mão nesse meio tempo, para não desfazer a sua escolha. O monitor de áudio só roda com a regra ligada.
- Filtro de Foco do QCYBattery: em Ajustes do Sistema > Foco > Filtros de Foco o Foco escolhe a cena de ANC e, ao sair, a cena anterior volta. O macOS não deixa um app descobrir qual Foco está ativo de outra forma, por isso a configuração fica lá e não numa lista dentro do app.

## 0.9.3 - 2026-11-25

### Corrigido

- Com um fone só no ouvido, o outro reporta 0% e aparecia como bateria vazia ("R 0%" na barra de menu, anel crítico) e podia disparar o aviso de bateria crítica. Agora 0% vale como "sem leitura": a barra de menu e os anéis mostram "—", o anel fica esmaecido e o aviso ignora aquele lado.

## 0.9.2 - 2026-11-25

### Corrigido

- Controles sem leitura do fone (efeito de som, balanço, volume do bipe, desligamento automático, LDAC e modo jogo) ficam inativos e esmaecidos, como já era o vocal boosted. Antes eles apareciam ativos com um valor padrão inventado, e um toque podia gravar no fone sobre um estado que o app nunca leu.

## 0.9.1 - 2026-11-25

### Corrigido

- O item da barra de menu aparecia só com "L n% · R n%", sem o ícone do fone: o símbolo customizado não é desenhado no rótulo da barra de menu. Agora o rótulo usa o símbolo de fone do sistema, alinhado pela linha de base com os outros itens da barra; as janelas e o popover seguem com o símbolo próprio.

## 0.9.0 - 2026-11-25

### Adicionado

- Editor de macro na aba Toques: o menu de cada gesto ganha "Macro no Mac…", com nome, comando de mídia, tipo da ação (atalho de teclado, Atalho, app/URL ou script), botão Testar e o aviso de que scripts rodam com as suas permissões. Sem a tela, o motor de macros da versão anterior não tinha como ser usado. Ao salvar, o app grava no gesto a função de mídia que serve de gatilho, e a música perde essa função naquele gesto; o texto do script nunca aparece em log.

## 0.8.1 - 2026-11-25

### Corrigido

- As abas Som e Ajustes mostravam "O fone não respondeu" ao mudar efeito, balanço, desligamento automático, volume dos avisos ou detecção de uso, embora o fone aplicasse a mudança: ele não avisa o valor novo nesses comandos, e o app só confirmava por aviso. Agora o app relê o estado logo depois de escrever e confirma pela leitura; uma escrita que realmente falha continua voltando ao valor anterior.

## 0.8.0 - 2026-11-25

### Adicionado

- Motor de macros no Mac: um comando de mídia vindo do fone pode disparar um atalho de teclado, um Atalho do app Atalhos, abrir um app ou URL, ou rodar um script shell ou AppleScript. Ainda não há tela para criar macros (vem no próximo PR). Para isso o app saiu do App Sandbox (ADR 0001), pois script, teclas e `shortcuts` não rodam dentro dele; o hardened runtime continua ligado. O app só executa o que você configurar, e o texto de script, argumentos e saída nunca vão para log.

## 0.7.0 - 2026-11-25

### Adicionado

- Ações no app Atalhos (e Spotlight/Siri) para definir o modo de ruído, definir o efeito de som e consultar a bateria de cada lado: dá para automatizar o fone (por exemplo, trocar para transparência ao chegar em casa) sem abrir o app. A escrita só é dada como feita depois que o fone confirma; sem conexão em 5 s ou sem eco, a ação falha com uma mensagem legível em vez de fingir sucesso.

## 0.6.0 - 2026-11-25

### Adicionado

- Notificação de bateria baixa por lado, em 20% (aviso) e 10% (crítico), com os dois limites ligáveis na aba Ajustes: dá para saber que um dos fones está acabando sem olhar a janela. Cada lado avisa uma vez por limite e só avisa de novo depois de carregar ou subir acima do limite com folga de 5 pontos, para não repetir quando a leitura oscila. A permissão de notificação só é pedida ao ligar um dos avisos.

## 0.5.0 - 2026-11-25

### Adicionado

- Aba Ajustes na janela principal com o desligamento automático do fone (desativado, 15, 30, 60 ou 90 min), o volume dos avisos em quatro níveis e a detecção de uso, além das preferências do app (barra de menu, Dock e abrir ao iniciar sessão): antes só dava para mexer no fone pelo app oficial da QCY. A detecção de uso mantém o controle de música e o ANC ao colocar o fone como já estavam, e o volume só grava ao soltar o controle. Atalho global, regras de ANC por contexto e alertas de bateria vêm depois.

## 0.4.0 - 2026-11-25

### Adicionado

- Aba Toques na janela principal para remapear os gestos do fone (1, 2 e 3 toques, esquerdo e direito) entre as funções que o fone aceita: antes só dava para mudar isso no app oficial da QCY. O fone não expõe 4 toques nem toque longo, então esses não aparecem; a troca só vale depois que o fone confirma a escrita.

## 0.3.0 - 2026-11-25

### Adicionado

- Aba Som na janela principal, com os efeitos de som do fone (Espacial, Padrão, Pop e Graves pesados), a voz reforçada e o balanço entre esquerdo e direito: antes só dava para mexer nisso no app oficial da QCY. A voz reforçada só vale na transparência (o fone não tem esse ajuste fora dela), então o botão fica desabilitado nos outros modos, e o balanço só grava ao soltar o controle para não inundar o link.

## 0.2.0 - 2026-11-25

### Adicionado

- Item na barra de menu com o resumo "L 90% · R 91%" e um popover com os anéis de bateria, o seletor de ANC e os botões Abrir e Encerrar: dá para ver a bateria e trocar o ruído sem abrir a janela. O preset de som entra quando o QCYKit expuser os comandos de som.
- Preferências para mostrar o app na barra de menu e no Dock (sempre ao menos uma das duas ligada, para o app nunca ficar sem entrada) e para abrir no login, numa janela de Ajustes mínima (Cmd+,). A aba de Ajustes completa vem depois.

## 0.1.0 - 2026-11-25

### Alterado

- O app saiu do repositório do LogiBattery para um repositório próprio, com versão e release independentes: antes qualquer mudança no fone subia a versão do LogiBattery e vice-versa. O protocolo do fone vem do pacote QCYKit 0.1.0. Comportamento da janela igual ao do LogiBattery 0.5.0.
