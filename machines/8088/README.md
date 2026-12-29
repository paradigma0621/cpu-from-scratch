# Intel 8088

Um computador completo com um **8088** construído com a HDL do nand2tetris, a
partir das **minhas** portas dos projetos 1–3 do Hack (Nand → Not → ... →
Register), em [`../hack/projects`](../hack/projects).

Nasceu como cópia do [`../8086`](../8086). O 8088 é o mesmo processador por dentro (a
mesma EU, o mesmo microcódigo, as mesmas instruções), mas conversa com o mundo de 8 em
8 bits. Foi o chip do IBM PC: a placa ficava mais barata. Veja
[o que muda](#o-que-muda-em-relação-ao-8086).

A CPU reproduz a estrutura interna do 8088: BIU com fila de pré-busca de 4 bytes
e EU **microprogramada**, com loader, Group Decode ROM, Translation ROM, ROM de
microcódigo, tmpA/tmpB/tmpC, sub-rotina de um nível e a operação X que serve as
oito operações da ALU. O computador tem RAM, ROM, temporizador, controlador de
interrupções, porta serial e disco IDE.

![hierarquia](docs/hierarquia.png)

## O que muda em relação ao 8086

| | 8086 | 8088 | Onde |
|---|---|---|---|
| Dados | 16 linhas (AD15–AD0) | 8 linhas (AD7–AD0); A15–A8 ficam firmes o ciclo todo | `BIU`, `AddressLatch` |
| Palavra | 1 ciclo em endereço par, 2 em ímpar | sempre 2 ciclos: byte baixo, depois o alto | `BIU` |
| Fila | 6 bytes, busca 2 por vez | 4 bytes, busca 1 por vez | `PrefetchQueue` |
| Pinos | `bhe`, `mio` (1 = memória) | sem BHE, `iom` (1 = E/S) | `CPU8088` |
| Memória | dois bancos de bytes | um byte por acesso | `Memory8088` |
| Disco IDE | porta de dado de 16 bits | o `IN AX,DX` vira 1F0h + 1F1h; a controladora junta as metades | `IDE` |

A **EU não mudou** (`EU.hdl` é idêntico). A BIOS também é a mesma, fora a mensagem.

Na placa simulada, o DOS 6.22 chega a "Starting MS-DOS" em 141 ms; no 8086, em 112 ms.
É o preço do barramento estreito: **26% mais tempo** com o mesmo clock.

Para ver as diferenças linha a linha, a partir da raiz do repositório (os chips iguais
conservam o cabeçalho "Computador 8086", para não aparecerem à toa):

```sh
diff -ur -x '*.tst' -x '*.cmp' -x '*.out' -x '*ROM.hdl' machines/8086/hdl machines/8088/hdl
```

Comparar com o 8088 real, acesso por acesso, mostrou dois pontos em que o microcódigo do
8086 dava o resultado certo por um caminho diferente. Já estão corrigidos nas duas máquinas:

- a interrupção lê o vetor **antes** de empilhar FLAGS, CS e IP (antes, lia depois);
- deslocamento com CL = 0 grava o operando de volta na memória, mesmo sem mudá-lo.

## Status

- [x] Chips das camadas 1–5 (lógica → computador), cada um com `.tst`/`.cmp`
- [x] Todos os chips carregam e rodam no simulador oficial (HardwareSimulator)
- [x] Microcódigo: 496 microinstruções, montado por `tools/uasm.py`
- [x] Conjunto de instruções do 8088 completo, incluindo as não documentadas
- [x] Conferido contra 84.152 testes capturados de um **8088 real** (AMD D8088, suíte
      SingleStepTests): registradores, flags, memória e cada acesso da EU ao
      barramento, na ordem; também com estados de espera
- [x] HDL traduzido para Verilog e simulado no iverilog (reaproveita o
      `hdl2v.py` do Hack)
- [x] Computador inteiro roda um monitor com serial, temporizador e interrupções
- [x] Disco IDE: lê e grava uma imagem `.img`; a mesma ROM roda no QEMU
- [x] BIOS mínima (`sw/bios.S`): dá boot no MS-DOS 6.22 pelo disco IDE
- [x] Assembler 8086 que roda dentro do DOS (`sw/dos/asm`), igual ao NASM byte a byte
- [x] Depurador no DOS (`sw/dbg`): passo a passo, breakpoints, linhas do fonte e rótulos do `.MAP`
- [x] Circuito no Logisim Evolution, com o disco IDE: gerado a partir dos `.hdl` e com a
      fiação conferida com eles; o computador inteiro já roda o `ola.S`;
      falta testar a BIOS e o disco
- [ ] FPGA (Tang Nano 9K): bitstream pronto e simulado (boot do DOS, vídeo, teclado e
      disco); falta gravar na placa ([`tang9k/`](tang9k/README.md))

## Arquitetura

- **CPU8088 = BIU + EU.** A BIU tem os segmentos, o PC de pré-busca, o somador
  de endereços (segmento·16 + offset) e a fila de 4 bytes. A EU é controlada
  por microcódigo de 48 bits por palavra.
- **Barramento**: ciclos T1–T4 com Tw, pinos do modo mínimo, mas com `ad` (saída)
  e `dataIn` (entrada) separados, porque a HDL não tem pinos bidirecionais.
- **Computador**: AddressLatch, Memory8088 (RAM + ROM de 64 KB em F000:0000),
  IODecoder, PIC 8259, PIT 8253, UART 8250 e um disco IDE (subconjunto do ATA,
  com a imagem do disco num arquivo).

Detalhes em [`docs/arquitetura.md`](docs/arquitetura.md) e
[`docs/microcodigo.md`](docs/microcodigo.md).

## Como está construída

| Pasta | Conteúdo |
|---|---|
| `hdl/` | os chips (`.hdl`) e seus testes (`.tst`/`.cmp`), como nos projetos do curso |
| `microcodigo/` | `8086.uasm` (o microcódigo), `8086.lst` (listagem montada) e `ucode.json` |
| `sw/` | programas para a ROM (`monitor.S`, `ola.S`, `olamundo.c`, `disco.S`, `bios.S`); `sw/c/` tem o `crt0`, o script de linker e o `hw.h` dos programas em C; `sw/dos/` tem programas `.COM` para o DOS (`hello.S`) e `sw/dos/asm/`, um assembler 8086 que roda no DOS; `sw/dbg/` é o depurador `DBG.COM` (com o teste do passo a passo, o gerador do `.MAP` e o desmontador) |
| `tools/` | scripts Python (tabela abaixo) |
| `testes/` | `gera_testes.py` (modelos de referência que geram os `.tst`/`.cmp`) e `sst/` (amostra da SingleStepTests/8088, fora do git) |
| `sim/` | bancos de teste Verilog e primitivos (RAM16K, ROM32K, Nand, DFF) |
| `tang9k/` | o computador no FPGA Tang Nano 9K (ver [`tang9k/README.md`](tang9k/README.md)) |
| `logisim/` | `computador8088.circ`, o computador no Logisim Evolution |
| `docs/` | `arquitetura.md`, `microcodigo.md`, `asm.md` (o assembler do DOS), diagrama de hierarquia (`.dot`/`.png`/`.svg`) |
| `build/` | saídas geradas (Verilog, simulações, logs); fora do git |

| Script | O que faz |
|---|---|
| `tools/uasm.py` | monta o microcódigo e gera as 4 ROMs em HDL |
| `tools/gera_verilog.py` | HDL → Verilog em `build/gen/`, usando `../hack/fpga/tools/hdl2v.py` |
| `tools/testa.py` | roda os `.tst` no simulador oficial e no iverilog |
| `tools/sst.py` | roda a suíte SingleStepTests contra a CPU |
| `tools/baixa_sst.py` | baixa a amostra da SingleStepTests para `testes/sst/` |
| `tools/monta.py` | monta (`.S`, GNU as) ou compila (`.c`, gcc-ia16) um programa 8086 e gera a imagem da ROM `.bin` |
| `tools/hdl_circ.py` | gera circuitos do `.circ` a partir dos `.hdl` (usado no `IDE` e no `Disk`) |
| `tools/disco_logisim.py` | imagem de disco `.img` → `.logisim.hex`, para carregar no `Disk` do Logisim |
| `tools/rom_circ.py` | leva as ROMs de microcódigo do HDL para o `logisim/computador8088.circ` (`--verifica` confere no Logisim) |
| `tools/rom_tst.py` | converte um `.bin` em comandos `set ROM32K[i]` dentro de um `.tst` |
| `tools/roda.py` | roda o computador inteiro com um programa (Verilator; `--sim iverilog` opcional; `--teclado` liga o teclado do terminal) |
| `tools/com.py` | monta (`.S`) ou compila (`.c`, gcc-ia16) um programa para o DOS (`.COM`, origem 100h) e copia para a imagem do disco |
| `tools/testa_asm.py` | testa o assembler do DOS contra o NASM, no Linux, no DOS do QEMU (`--dos`) e no 8088 de HDL (`--sim`) |
| `tools/testa_mapa.py` | testa o `.MAP` do debugger (`sw/dbg/mapa.c`) contra o mapa e a listagem do NASM (`--dos`: também dentro do DOS) |
| `tools/testa_dis.py` | testa o desmontador do debugger (`sw/dbg/dis.c`) contra o `ndisasm`, com ida e volta pelo NASM e pelo ASM (`--dos`: o `DIS.COM` dentro do DOS) |
| `tools/testa_dbg.py` | testa o depurador (`DBG.COM`) numa sessão digitada no DOS do QEMU (`--sim`: também no 8088 de HDL) |
| `tools/diagrama.py` | desenha `docs/hierarquia.png` a partir dos `.hdl` |

## Decisões de projeto

- **Só portas do curso.** Os chips básicos são os meus, dos projetos 1–3 do
  Hack; RAM16K, ROM32K e DFF são os built-ins do simulador.
- **ROMs como redes de Mux.** As quatro ROMs (microcódigo, dispatch,
  translation, group decode) são geradas como diagramas de decisão binária com
  nós compartilhados, para continuarem sendo HDL do curso.
- **Microcódigo escrito do zero**, mas com a organização do 8086 real
  (fonte → destino, tmpA/tmpB/tmpC, loader, sub-rotinas de um nível).
- **Barramentos separados** em vez de pinos bidirecionais (limitação da HDL).

## Limitações

- O comportamento de cada instrução é o do 8088, mas não a contagem de clocks: nos
  mesmos 84.152 testes, a soma é 12% menor que a do chip real, e 32% das instruções
  gastam exatamente o mesmo. O microcódigo é próprio; igualar o tempo exigiria refazê-lo
  linha a linha como o da Intel, junto com o ritmo da pré-busca. As maiores diferenças
  estão em MUL, DIV, AAM, AAD e nos deslocamentos por CL, mais rápidos aqui.
- Não modelados: HOLD/HLDA, TEST/WAIT, LOCK, modo máximo.
- PIC, PIT e UART são versões simplificadas dos chips do PC.

## Para executar

Ver [`RUNBOOK.md`](RUNBOOK.md).

## Referências

- SingleStepTests/8088: https://github.com/SingleStepTests/8088
- Pré-busca do 8088, por Ken Shirriff: https://www.righto.com/2024/03/8088-prefetch-circuitry.html
- Diagrama de blocos do 8086 (Wikimedia)
- *The Elements of Computing Systems*, 2ª ed., caps. 1–3
- *Operating Systems: Three Easy Pieces*
- PDFs ficam em `third_party/`, fora do git
