# Arquitetura

![hierarquia](hierarquia.png)

## Camadas

O projeto segue a progressão do nand2tetris. Cada chip é um `.hdl` em `hdl/`, com
o número da camada no cabeçalho. As portas básicas (Not, And, Or, Xor, Mux, DMux,
Mux16, Mux4Way16, Mux8Way16, Or8Way, HalfAdder, FullAdder, Add16, Inc16, Bit,
Register) são **as suas**, dos projetos 1–3. RAM16K, ROM32K e DFF são os
built-ins do curso.

| Camada | Chips |
|---|---|
| 1 lógica | Or16Way, Xor16, Mux4Way, Mux8Way, Mux32Way, Mux32Way16, DMux16Way, DMux32Way, Parity8 |
| 2 aritmética | Adder16C, ALU8086, Shifter8086, DecimalAdjust, AddressAdder, JccEval |
| 3 memória | RegisterW, Register8, RegFile8086, RegRead8086, SegRegs, FlagsReg, PrefetchQueue, LoopCounter |
| 4 CPU | BIU (BusArbiter, BusCycle), EU (LoaderRegs, LoaderLogic, InstrDecode, MicroPC, MicroNext, RegSelect), UcodeROM, DispatchROM, TranslationROM, GroupDecodeROM, CPU8088 |
| 5 computador | AddressLatch, Memory8088, IODecoder, PIC8259, PIT8253, UART8250, IDE, Disk, Computer8088 |

## CPU8088 = BIU + EU

**BIU** (Bus Interface Unit). Contém os segmentos ES CS SS DS, o PC (endereço da
próxima pré-busca), IND e OPR (endereço e dado das operações da EU), o somador de
endereços (segmento·16 + offset) e a fila de 4 bytes. Enquanto a EU executa, a
BIU busca instruções, um byte por vez, sempre que cabe mais um na fila.
Um pedido da EU tem prioridade no próximo ciclo. O IP que a EU enxerga é
`PC − bytes na fila`; escrever no IP esvazia a fila (é o desvio).

Ciclo de barramento: **T1** (endereço + ALE) → **T2** (RD) → **T3** (dado; com
READY=0 repete: Tw) → **T4**. O barramento de dados tem 8 bits, então toda
palavra vira dois ciclos: o byte baixo no endereço IND, o alto em IND+1. O INTA também
faz dois ciclos. A15–A8 não são multiplexados com dados e ficam firmes do T1 ao T4. Os pinos são os do modo mínimo,
mas com os barramentos separados (`ad` sai, `dataIn` entra), porque o HDL não
tem pinos bidirecionais. A trava de endereço fica fora da CPU (AddressLatch).

**EU** (Execution Unit). É controlada por microcódigo (ver
[microcodigo.md](microcodigo.md)):

- **Loader** (LoaderRegs + LoaderLogic). Estados FC (1º byte) → PD (decodifica:
  prefixo? ModR/M?) → SC (ModR/M) → DS (despacha). Se o operando está na
  memória, entra antes na rotina de EA escolhida pela Translation ROM, com o
  retorno (SR) apontando para a rotina da instrução. No `rni` verifica NMI,
  INTR e TF, exceto logo após carregar um segmento ou STI.
- **Microsequenciador** (MicroPC + MicroNext): uPC, SR (um nível), desvios
  condicionais.
- **Caminho de dados**: um barramento interno de 16 bits (Mux32Way16), os 8
  registradores gerais, tmpA/tmpB/tmpC, a ALU, as flags e o contador de laço
  (MUL, DIV, deslocamento por CL).

## Por que alguns chips vêm em pares (estado + lógica)

O simulador oficial recusa um chip que tenha um "círculo" entre as peças. Ele
analisa peça por peça: se *alguma* entrada de uma peça afeta *alguma* saída sem
passar por um flip-flop, ele supõe que essa entrada afeta *todas* as saídas.
Então uma peça que mistura registradores com lógica combinacional cria laços
falsos. Exemplo: o loader dá `exec` (de um flip-flop) e recebe `rni`, que
depende de `exec`.

A solução é a disciplina clássica de projeto síncrono. Onde há realimentação,
cada chip ou é **só estado** (todas as entradas vão para flip-flops: LoaderRegs,
MicroPC, BusCycle, RegFile8086) ou é **só lógica** (LoaderLogic, MicroNext,
BusArbiter, RegRead8086). Pelo mesmo motivo:

- a BIU **guarda o pedido da EU** quando o ciclo começa, como o 8086 real faz.
  Assim todas as entradas da BIU são "com clock" e o par BIU ↔ EU não forma laço;
- INTR e NMI são amostrados num flip-flop (o 8086 também os amostra no clock);
- PIC, PIT e UART geram as interrupções a partir de registradores.

## O computador

| Faixa | Dispositivo |
|---|---|
| 00000–EFFFF | RAM (30 × RAM16K) |
| F0000–FFFFF | ROM (ROM32K): programa de `sw/`, o reset começa em FFFF0 |
| porta 20h–21h | PIC8259: IRQ0 = temporizador (INT 8), IRQ4 = serial (INT 0Ch); 21h = máscara, 20h = EOI |
| porta 40h–43h | PIT8253: escrever N em 40h (byte baixo, alto) → IRQ0 a cada N clocks |
| porta 3F8h–3FFh | UART8250 (COM1): 3F8h dado, 3F9h IER, 3FDh LSR |
| porta 1F0h–1F7h | IDE (disco): 1F0h dado (um byte por acesso; o par 1F0h/1F1h forma a palavra), 1F2h quantos setores, 1F3h–1F5h LBA, 1F7h comando (20h ler, 30h gravar) / status |

O disco IDE foi feito para barramentos de 16 bits: a porta 1F0h é de palavra. No 8088,
`IN AX,DX` vira dois ciclos, em 1F0h e 1F1h, e 1F1h já é outro registrador (o de erro).
A controladora resolve com um flip-flop, `alto`, que lembra se o byte baixo já passou: o
acesso seguinte é o do byte alto, e só depois dele o ponteiro avança. Na escrita, o byte
baixo espera num Register8. As placas XT-IDE fazem algo parecido. Assim a BIOS é a mesma
do 8086. As saídas de leitura dos periféricos são juntadas por OU, então cada periférico só responde quando é o selecionado.

O disco é como o RAM16K: a controladora (`IDE.hdl`) é feita de portas, e a
mídia (`Disk`) é um primitivo. No Verilog, `sim/prims/Disk.v` lê a imagem de
`+disco=<arquivo.img>` (até 2 MB) e grava cada palavra de volta no arquivo. No
simulador oficial, `hdl/Disk.hdl` é um RAM16K (64 setores), só para os testes.
O disco nunca fica ocupado (BSY = 0), mas os programas devem testar BSY e DRQ
como num disco real: assim a mesma ROM roda no QEMU (`-M isapc`), cujo IDE
fica nas mesmas portas.

Por fora, a memória tem 1 M × 8 bits. Por dentro, o RAM16K guarda dois bytes por palavra,
e A0 escolhe qual sai. Como ele grava palavras inteiras, a escrita de um byte combina o byte novo
com o byte vizinho já guardado (leitura-modificação-escrita).

## O que não é idêntico ao 8088

- **Tempo**: o comportamento é o do 8088 instrução por instrução, mas a contagem
  de clocks não (12% menor na soma da SingleStepTests). Nosso loader gasta clocks que o 8088 sobrepõe, e o WR dura só T3.
- Não modelados: HOLD/HLDA, o pino TEST (WAIT não espera), o modo máximo
  (S0–S2, QS como pinos do 8288), LOCK.
- Os periféricos são versões simplificadas: sem programação por ICW, sem divisor
  de baud rate, só o canal 0 do 8253. O IDE só tem os comandos 20h/30h, LBA
  de 16 bits e um drive.
