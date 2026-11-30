# Protocolo BLE de bateria — JBL (Tune Flex e Tune 230NC TWS)

Fones JBL dessa linha não expõem o Battery Service padrão do Bluetooth (`0x180F`) com níveis separados de esquerdo, direito e estojo. A leitura de bateria existe apenas em um canal GATT proprietário.

## Serviço e características GATT

| Elemento | UUID | Papel |
|---|---|---|
| Serviço proprietário | `65786365-6C70-6F69-6E74-2E636F6D0000` | Canal de controle e telemetria |
| Característica `…0001` | `65786365-6C70-6F69-6E74-2E636F6D0001` | Notificações enviadas pelo fone |
| Característica `…0002` | `65786365-6C70-6F69-6E74-2E636F6D0002` | Escrita de comandos para o fone |

## Mensagens escritas pelo app

O BudDock nunca escreve nada no fone além destas duas mensagens na característica `…0002`:

| Ação | Bytes (hex) | Quando é usada |
|---|---|---|
| Ligar notificações | `aa 9b 02 01 01` | Logo após assinar `…0001` |
| Pedir bateria | `aa 25 01 00` | Na conexão inicial e nas consultas periódicas |

Comportamento por modelo:
- **JBL Tune Flex**: após assinar `…0001` e enviar `aa 9b 02 01 01`, o fone empurra o quadro de bateria sozinho e também responde a `aa 25 01 00`.
- **JBL Tune 230NC TWS**: só envia o quadro de bateria em resposta à consulta `aa 25 01 00`.

## Formato do quadro

Todo quadro nesse canal segue o envelope:

```text
aa <cmd> <tamanho> <payload>
```

- `aa`: byte inicial fixo (`0xAA`).
- `<cmd>`: identificador do comando (`0x25` para bateria).
- `<tamanho>`: quantidade de bytes do `<payload>` (1 byte, sem contar os 3 bytes do cabeçalho). Um quadro válido precisa ter ao menos `3 + tamanho` bytes.

No relatório de bateria (`cmd = 0x25`), o payload começa com o opcode `0x01`:

```text
aa 25 0d 01 00 00 L R 00 CASO <tensoes>
```

### Tabela de offsets do quadro de bateria

Offsets contando `0xAA` como byte `0`:

| Offset | Campo | Descrição |
|---:|---|---|
| 0 | Cabeçalho | Fixo `0xAA` |
| 1 | Comando | `0x25` (bateria) |
| 2 | Tamanho | Tamanho do payload (`0x0D` = 13 nos quadros completos) |
| 3 | Opcode (`payload[0]`) | `0x01` (relatório de bateria; na consulta é `0x00`) |
| 4–5 | Reservado | `00 00` nas capturas observadas |
| 6 | Lado esquerdo (`L`) | Byte de bateria do fone esquerdo |
| 7 | Lado direito (`R`) | Byte de bateria do fone direito |
| 8 | Reservado | `00` nas capturas observadas |
| 9 | Estojo (`CASO`) | Byte de bateria do estojo |
| 10–15 | Tensões | 6 bytes ao fim do quadro (ver seção abaixo) |

Um quadro sem os 6 bytes finais de tensão ainda é aceito pelo parser desde que tenha pelo menos 10 bytes e respeite `3 + tamanho`.

### Codificação de cada byte de bateria

Cada um dos bytes nos offsets 6, 7 e 9 carrega duas informações:

- **Bit 7 (`0x80`)**: flag de carregamento (`1` = carregando, `0` = não carregando). Ex.: `0xA8` (`0x80 | 40`) significa 40% carregando.
- **Bits 0–6 (`b & 0x7F`)**: porcentagem inteira (`1` a `100`).
- **Sem leitura**: `0x7F` (com ou sem o bit de carga, isto é, `0x7F` e `0xFF`, quando o fone está guardado no estojo ou desconectado) e `0%` (`0x00` ou `0x80`) indicam ausência de leitura e ficam de fora da lista de componentes devolvida pelo parser. Um quadro válido onde nenhum dos três lados tem leitura devolve lista vazia `[]` (diferente de `nil`, reservado para quadros que não são de bateria).

### Exemplos de quadros

Capturas reais do **JBL Tune Flex**:

- `aa 25 0d 01 00 00 28 50 00 5a 90 0e 84 0f 64 10` -> esquerdo 40%, direito 80%, estojo 90%.
- `aa 25 0d 01 00 00 1e 50 00 5a 44 0e 84 0f 64 10` -> esquerdo 30%, direito 80%, estojo 90%.

Exemplo público do **JBL Tune 230NC TWS** (documentação aberta, não medido):

- `aa 25 0d 01 00 00 0a 1e 00 4e 10 0e 78 0e cc 0c` -> esquerdo 10%, direito 30%, estojo 78%.

## Tensões no fim do quadro

Os 6 bytes finais (`offsets 10–15`) parecem ser três inteiros de 16 bits sem sinal em *little-endian* representando a tensão em milivolts (mV) de esquerdo, direito e estojo. Nas duas capturas do Tune Flex:

- `90 0e` = 3728 mV, `84 0f` = 3972 mV, `64 10` = 4196 mV (40%, 80%, 90%)
- `44 0e` = 3652 mV, `84 0f` = 3972 mV, `64 10` = 4196 mV (30%, 80%, 90%)

Essa interpretação é uma hipótese não verificada e o app não consome esses bytes.

## Outros quadros observados (fora de escopo)

Durante a inspeção do canal também apareceram quadros com `cmd 0x91` contendo bytes que parecem indicar detecção de uso (*in-ear*) por lado. O BudDock ignora qualquer comando diferente de `0x25` com opcode `0x01`; `cmd 0x91` está fora de escopo.

## Limites de atualização

O nível de bateria só atualiza quando o fone anuncia espontaneamente uma notificação em `…0001` ou quando o app envia `aa 25 01 00` em `…0002`. Por isso o contrato em `JBLProtocol` combina consulta periódica (`queryInterval`, 2 min) com prazo de validade da leitura (`readingLifetime`, 5 min), evitando exibir porcentagem antiga como se estivesse viva.

## O que foi medido e o que é hipótese

- **Medido ao vivo (JBL Tune Flex)**: serviço e características GATT (`…0000`, `…0001`, `…0002`), ativação com `aa 9b 02 01 01`, envio espontâneo do quadro ao assinar, resposta a `aa 25 01 00`, offsets 0–9 de `cmd 0x25` com opcode `0x01` e as duas capturas de bateria acima.
- **Referência externa (JBL Tune 230NC TWS)**: comportamento de responder apenas à consulta e exemplo de quadro vêm da documentação pública `ncr/omarchy-headphones` (`PROTOCOL.md`), usada apenas como referência de formato — nenhum código foi copiado e nenhum Tune 230NC TWS foi medido diretamente.
- **Hipóteses não verificadas**: interpretação dos bytes 10–15 como tensões em mV *little-endian*, significado exato dos bytes reservados (`4`, `5` e `8`) e semântica dos bytes de detecção de uso no `cmd 0x91`.
