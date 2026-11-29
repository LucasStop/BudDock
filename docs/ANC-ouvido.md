# Roteiro de teste de ouvido — submodos de ANC

Status: aguardando teste do Lucas

## Por quê
O fone não reporta nível de ruído por BLE. Antes de construir qualquer automação (Adaptativo + Regras de Contexto, ou microfone do Mac), é preciso saber se os 5 submodos medidos em `0x17` soam diferentes o bastante, por ambiente, para justificar escolher um deles sozinho. O resultado decide entre as opções A, B e C abaixo.

## Preparo
- Fone conectado, firmware 2.0.6, app QCYBattery 0.12.0 ou mais novo, aba Status (ou popover da barra de menu).
- Mesmo volume e mesma faixa de música/ruído branco em todo o teste; começar sempre em Normal para ter referência.
- Um ambiente por rodada; não trocar de lugar no meio da rodada.
- Esperar cerca de 3 segundos depois de cada troca antes de avaliar (o Adaptativo precisa estabilizar).

## Ambientes
1. **Silêncio**: quarto ou escritório fechado.
2. **Ruído constante**: ventilador ou ar-condicionado ligado, ou rua com trânsito contínuo.
3. **Vento**: janela aberta com corrente de ar, ou caminhando na rua com vento.

## Ordem dentro de cada ambiente
Normal (referência) → Adaptativo → Interno 1, 2, 3 → Transporte 1, 2, 3 → Ruidoso 1, 2, 3 → Antivento. Total de 12 cenas por ambiente. Transparência não entra neste roteiro.

## Como anotar
Nota de 1 a 5 (5 = melhor) e marcar `x` quando houver o incômodo.

| Ambiente | Submodo | Nível | Supressão (1–5) | Pressão no ouvido | Chiado | Voz própria estranha | Observação |
|---|---|---|---|---|---|---|---|
| Silêncio | Normal | – | | | | | |
| Silêncio | Adaptativo | – | | | | | |
| Silêncio | Interno | 1 | | | | | |
| Silêncio | Interno | 2 | | | | | |
| Silêncio | Interno | 3 | | | | | |
| Silêncio | Transporte | 1 | | | | | |
| Silêncio | Transporte | 2 | | | | | |
| Silêncio | Transporte | 3 | | | | | |
| Silêncio | Ruidoso | 1 | | | | | |
| Silêncio | Ruidoso | 2 | | | | | |
| Silêncio | Ruidoso | 3 | | | | | |
| Silêncio | Antivento | – | | | | | |
| Ruído constante | (mesmas 12 linhas) | | | | | | |
| Vento | (mesmas 12 linhas) | | | | | | |

Copiar a tabela inteira para cada ambiente ao preencher.

## Perguntas finais
1. O Adaptativo, sozinho, foi igual ou melhor que o melhor submodo fixo em cada ambiente?
2. Algum submodo fixo foi claramente melhor que o Adaptativo em algum ambiente? Qual, em qual ambiente?
3. O Antivento ajudou só no vento ou também incomodou nos outros dois ambientes?
4. Houve diferença audível entre os níveis 1, 2 e 3? Em qual ambiente?
5. Houve troca perceptível do Adaptativo (variação sozinha) durante a rodada?

## Decisão a partir do resultado
- **A, nada novo**: o Adaptativo empata ou ganha em todos os ambientes. Registrar a conclusão aqui e encerrar.
- **B, Adaptativo + Regras de Contexto**: o Adaptativo basta, mas em alguns contextos (chamada, Foco) outro submodo fixo compensa. Reaproveita `ContextRulePolicy`, sem microfone.
- **C, microfone do Mac**: um submodo fixo ganha de forma clara e consistente por faixa de ruído. O app amostraria o microfone embutido do Mac (só RMS, sem gravar), com histerese e cooldown, pausando em chamada. Exige protótipo de tela aprovado e permissão de microfone.

## Resultado
(a preencher depois do teste)
