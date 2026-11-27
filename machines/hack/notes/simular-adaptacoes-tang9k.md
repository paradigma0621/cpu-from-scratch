- [1. Eu pretendo adaptar todo o projeto do nand2tetris dessa pasta para ser executado no tang 9k. Sei que para isso precisarei redimensionar a memória RAM, ROM e da Screen. Porém quero simular as adaptações antes de enviar pro Tang 9k. Tem como?](#1-eu-pretendo-adaptar-todo-o-projeto-do-nand2tetris-dessa-pasta-para-ser-executado-no-tang-9k-sei-que-para-isso-precisarei-redimensionar-a-memória-ram-rom-e-da-screen-porém-quero-simular-as-adaptações-antes-de-enviar-pro-tang-9k-tem-como)
  - [1.1. Dentro do próprio nand2tetris (limitado)](#11-dentro-do-próprio-nand2tetris-limitado)
  - [1.2. Traduzir para Verilog e simular no PC (o caminho certo)](#12-traduzir-para-verilog-e-simular-no-pc-o-caminho-certo)
  - [1.3. O orçamento de memória](#13-o-orçamento-de-memória)
  - [1.4. Dois problemas que a simulação vai mostrar antes do FPGA](#14-dois-problemas-que-a-simulação-vai-mostrar-antes-do-fpga)
  - [1.5. Para chegar ao FPGA depois](#15-para-chegar-ao-fpga-depois)
- [2. Vamos dar um passo atrás. quero entender TUDO o que você fez até poder chegar a esse resultado de estar rodando o KbdBits.asm. Você pegou todos e cada um dos meus arquivos .hdl e os usou para construir o computador que seria montado no tang 9k?](#2-vamos-dar-um-passo-atrás-quero-entender-tudo-o-que-você-fez-até-poder-chegar-a-esse-resultado-de-estar-rodando-o-kbdbitsasm-você-pegou-todos-e-cada-um-dos-meus-arquivos-hdl-e-os-usou-para-construir-o-computador-que-seria-montado-no-tang-9k)
  - [2.1. O que fiz, em ordem](#21-o-que-fiz-em-ordem)
  - [2.2. O que isso significa](#22-o-que-isso-significa)
  - [2.3. Dá para usar o seu HDL? Em boa parte, sim](#23-dá-para-usar-o-seu-hdl-em-boa-parte-sim)
- [3. O que especificamente faz o tradutor automático? Dá de eu pegar meus arquivos HDL e apenas fazer substituições de blocos pra obter o código legível pelo verilog?](#3-o-que-especificamente-faz-o-tradutor-automático-dá-de-eu-pegar-meus-arquivos-hdl-e-apenas-fazer-substituições-de-blocos-pra-obter-o-código-legível-pelo-verilog)
  - [3.1. Caso fácil: seu `Mux.hdl`](#31-caso-fácil-seu-muxhdl)
  - [3.2. Onde deixa de ser só substituição (exemplos dos seus arquivos)](#32-onde-deixa-de-ser-só-substituição-exemplos-dos-seus-arquivos)
  - [3.3. O que o tradutor faria](#33-o-que-o-tradutor-faria)
  - [3.4. Minha sugestão](#34-minha-sugestão)
- [4. Como ficou a arquitetura da memória final que vai pro FPGA Tang 9K?](#4-como-ficou-a-arquitetura-da-memória-final-que-vai-pro-fpga-tang-9k)
  - [4.1. Visão geral: o que existe dentro do chip](#41-visão-geral-o-que-existe-dentro-do-chip)
  - [4.2. O mapa de endereços que o programa enxerga](#42-o-mapa-de-endereços-que-o-programa-enxerga)
  - [4.3. Como o seu `Memory.hdl` faz o roteamento](#43-como-o-seu-memoryhdl-faz-o-roteamento)
  - [4.4. Como cada memória ocupa os blocos](#44-como-cada-memória-ocupa-os-blocos)
  - [4.5. O tempo de cada instrução: 2 clocks](#45-o-tempo-de-cada-instrução-2-clocks)
  - [4.6. O que já existe e o que falta](#46-o-que-já-existe-e-o-que-falta)


# 1. Eu pretendo adaptar todo o projeto do nand2tetris dessa pasta para ser executado no tang 9k. Sei que para isso precisarei redimensionar a memória RAM, ROM e da Screen. Porém quero simular as adaptações antes de enviar pro Tang 9k. Tem como?
  
Sim, dá. Na verdade simular antes é o caminho recomendado. Você tem duas formas de fazer isso, e a segunda é a que realmente vale, porque o Tang 9K não lê `.hdl`.

## 1.1. Dentro do próprio nand2tetris (limitado)

Dá para escrever um `Memory.hdl` alternativo com RAM menor, montado com `RAM4K`/`RAM512` em vez de `RAM16K`, e testar com `.tst` no HardwareSimulator. O problema é que `ROM32K`, `Screen` e `Keyboard` são chips built-in de tamanho fixo, e o display gráfico só funciona com o `Screen` original. Serve para validar a lógica de decodificação de endereços e nada além disso.

## 1.2. Traduzir para Verilog e simular no PC (o caminho certo)

Para sintetizar no Tang 9K você vai ter que reescrever o hardware em Verilog de qualquer jeito, e é nessa versão que a simulação faz sentido. Você já tem `iverilog` e `gtkwave` instalados:

- **iverilog + gtkwave**: testbench, forma de onda, comparação com os `.cmp` que você já tem.
- **Verilator + SDL** (`sudo apt install verilator libsdl2-dev`): compila o Verilog para C++ e abre uma janela mostrando o framebuffer em tempo real, com o teclado do PC alimentando o registrador KBD. É o mais próximo de "rodar o Hack no FPGA" sem ter o FPGA.
- Os `.hack` já estão no formato do `$readmemb` (uma palavra binária por linha), então carregar a ROM no simulador sai direto: `$readmemb("Pong.hack", rom);`.

## 1.3. O orçamento de memória

O GW1NR-9 do Tang Nano 9K tem 26 blocos de BSRAM de 18 Kbit. Em largura de 16 bits cada bloco guarda 1K palavras, então cabem umas **26K palavras no total**.

|           | Hack original | Exemplo A    | Exemplo B    |
| --------- | ------------- | ------------ | ------------ |
| ROM       | 32K           | 16K          | 12K          |
| RAM       | 16K           | 8K           | 6K           |
| Screen    | 8K (512×256)  | 2K (256×128) | 8K (512×256) |
| **Total** | **56K** ❌    | **26K** ✅   | **26K** ✅   |

Programas Jack completos com o OS costumam passar de 20K instruções (o Pong tem cerca de 27K). Se você quiser rodá-los, a alternativa é deixar a ROM na PSRAM de 64 Mbit embutida ou na flash SPI, e aí a CPU precisa de ciclos de espera.

## 1.4. Dois problemas que a simulação vai mostrar antes do FPGA

1. **A BSRAM tem leitura síncrona.** A CPU do Hack espera que `M[A]` e `ROM[PC]` saiam no mesmo ciclo, como acontece no simulador. No FPGA a leitura atrasa um ciclo. As soluções mais comuns são registrar a memória na borda de descida do clock ou endereçar a ROM com o *próximo* PC. Seus `.cmp` dos projetos 3 e 5 servem como referência para comparar o comportamento.
2. **Mudar o mapa de memória quebra o software.** `SCREEN=16384` e `KBD=24576` no assembler, o heap 2048–16383 no `Memory.jack` e o 512×256 no `Screen.jack` dependem dele. Minha recomendação é **manter os endereços originais e só encolher a memória física**, ignorando os bits altos do endereço. Assim o assembler, o VM translator e o compilador continuam iguais, e só `Memory.jack` (tamanho do heap) e `Screen.jack` (dimensões) mudam.

## 1.5. Para chegar ao FPGA depois

O fluxo open source para o Tang 9K é Yosys (`synth_gowin`) + nextpnr-himbaechel + openFPGALoader; o pacote OSS CAD Suite traz tudo. Também dá para usar o Gowin EDA. No hardware você ainda vai precisar de um controlador de vídeo (HDMI ou o conector de LCD da placa) e de uma entrada de teclado. Pela UART USB da placa, usando um terminal no PC, é o mais simples.

Se quiser, posso montar a estrutura inicial: um diretório `fpga/` com a CPU e a ALU em Verilog, uma memória com tamanhos configuráveis por `parameter`, um testbench em iverilog que roda `Max.hack` e `Rect.hack` e compara com os `.cmp`, e depois o simulador com janela em Verilator + SDL. Qual configuração de memória você prefere: a A, a B ou ROM na PSRAM?

# 2. Vamos dar um passo atrás. quero entender TUDO o que você fez até poder chegar a esse resultado de estar rodando o KbdBits.asm. Você pegou todos e cada um dos meus arquivos .hdl e os usou para construir o computador que seria montado no tang 9k?
Não. **Não usei nenhum dos seus `.hdl` para construir o computador.** Eu escrevi o Verilog do zero, a partir da especificação do Hack (o comportamento que o livro define para a ALU, a CPU e a memória). Seus arquivos entraram em outro papel: as tabelas de teste do curso serviram para checar se o meu Verilog se comporta igual ao Hack. Detalho tudo abaixo.

## 2.1. O que fiz, em ordem

1. **Olhei a pasta.** Li o começo do seu `projects/5/Memory.hdl` para ver o mapa de memória, e conferi que `iverilog` e `gtkwave` estavam instalados.

2. **Escrevi 7 módulos Verilog em `fpga/rtl/`, de forma comportamental.** Isso quer dizer que descrevi *o que* o chip faz, e não *quais portas* ele usa:
   - `hack_alu.v`: uma linha para cada etapa (zx, nx, zy, ny, f, no), por exemplo `x1 = zx ? 0 : x`. Não há `Nand`, `Add16` nem `Mux16`.
   - `hack_cpu.v`: os registradores A, D e PC e a lógica de decodificação e de salto, escritos direto.
   - `hack_rom.v`, `hack_ram.v` e `hack_screen.v`: memórias descritas como vetor (`reg [15:0] mem[...]`), para o Yosys transformar em BSRAM.
   - `hack_memory.v`: equivale ao seu `Memory.hdl`, com a RAM reduzida para 6K.
   - `hack_computer.v`: liga tudo e implementa o esquema de 2 clocks por instrução.

3. **Criei a verificação em `fpga/sim/`.** O `tst2v.py` lê os `.tst` e `.cmp` **do curso**, que estão na sua pasta, e gera testbenches em Verilog. Rodei:
   - `projects/2/ALU.tst` contra a minha ALU;
   - `projects/5/CPU.tst` contra a minha CPU;
   - `ComputerAdd.tst`, `ComputerMax.tst` e `ComputerRect.tst` contra o computador inteiro, usando os `.hack` do projeto 5.

   No começo o CPU falhou em 8 linhas. Era diferença na forma de *inspecionar* o `DRegister[]` no simulador do curso, e não erro de lógica; ajustei o testbench.

4. **Rodei a síntese com o Yosys.** Descobri que a memória da tela tinha ido parar em LUTs em vez de BSRAM, corrigi o modo de escrita, e confirmei que cabe: 25 de 26 blocos.

5. **Montei o simulador com janela** (`sim/sim_sdl.cpp`, Verilator + SDL) e o demo `examples/KbdBits.asm`, que montei com o `tools/Assembler.sh` do curso.

Dos seus arquivos, li `Memory.hdl` (só o começo), os `.tst` e `.cmp` citados acima, o `Fill.asm` e o `Fill.hack`. **Nunca abri o seu `ALU.hdl` nem o seu `CPU.hdl`.** Também não alterei nada em `projects/`. Os arquivos temporários (programas de teste, venv do Yosys, headers do SDL) ficaram na pasta temporária da sessão.

## 2.2. O que isso significa

- **O que está garantido:** o meu Verilog produz as mesmas saídas que as tabelas oficiais nos testes da ALU, da CPU e do computador. Ele é *equivalente ao Hack* nos pontos que esses testes cobrem.
- **O que não está:** não é o *seu* computador. A sua ALU de portas, o seu `Add16`, o seu `PC` e a sua CPU não estão no FPGA. Os projetos 1 a 3, em especial, não aparecem em lugar nenhum.

## 2.3. Dá para usar o seu HDL? Em boa parte, sim

| Seus chips                                      | Dá para levar ao FPGA?                                                                                                       |
| ----------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------- |
| Projetos 1 e 2: portas, `Mux16`, `Add16`, `ALU` | Sim, tradução fiel                                                                                                           |
| Projeto 3: `Bit`, `Register`, `PC`              | Sim. `DFF` era primitivo no curso e vira um flip-flop                                                                        |
| Projeto 3: `RAM8` … `RAM16K`                    | **Não.** A `RAM16K` feita de registradores teria 262 mil flip-flops, e o chip tem 6.480. Essas viram BSRAM de qualquer jeito |
| Projeto 5: `CPU`, `Memory`, `Computer`          | `CPU` sim. `Memory` e `Computer` precisam das adaptações (BSRAM, 2 clocks)                                                   |
| `ROM32K`, `Screen`, `Keyboard`                  | Já eram built-in no curso; continuam sendo meus módulos                                                                      |

Uma forma de fazer isso é escrever um **tradutor automático de `.hdl` para Verilog**, que converte cada um dos seus chips como está, porta por porta. Só as memórias continuariam sendo os módulos de BSRAM. Depois eu rodaria os mesmos testes oficiais e a síntese, para confirmar que o computador montado com o *seu* HDL passa e cabe no chip. Feito a partir das suas portas, ele deve gastar mais LUTs que a versão comportamental, mas ainda deve sobrar muito espaço.

Quer que eu siga por esse caminho?

# 3. O que especificamente faz o tradutor automático? Dá de eu pegar meus arquivos HDL e apenas fazer substituições de blocos pra obter o código legível pelo verilog?
Sim, em boa parte é substituição de blocos, e você mesmo pode fazer. Alguns pontos, porém, não são só trocar texto: é preciso consultar a declaração de outro chip ou criar fios que o HDL não pede. O tradutor automático aplica essas mesmas regras em todos os seus `.hdl` de uma vez.

## 3.1. Caso fácil: seu `Mux.hdl`

```
CHIP Mux {                              module Mux(input a, input b, input sel,
    IN a, b, sel;                                  output out);
    OUT out;
    PARTS:                                  wire nsel, a1, a2;
    Not(in=sel, out=nsel);                  Not u0(.in(sel), .out(nsel));
    And(a=a, b=nsel, out=a1);               And u1(.a(a), .b(nsel), .out(a1));
    And(a=b, b=sel, out=a2);                And u2(.a(b), .b(sel), .out(a2));
    Or(a=a1, b=a2, out=out);                Or  u3(.a(a1), .b(a2), .out(out));
}                                       endmodule
```

As substituições são estas:

| HDL                              | Verilog                                                    |
| -------------------------------- | ---------------------------------------------------------- |
| `CHIP X { IN a, b[16]; OUT out;` | `module X(input a, input [15:0] b, output out);`           |
| `PARTS:` … `}`                   | (some) … `endmodule`                                       |
| `Chip(p=x, q=y);`                | `Chip uN(.p(x), .q(y));`, com um nome único por instância  |
| `a[0..7]`                        | `a[7:0]` (a ordem se inverte)                              |
| `false` / `true`                 | `1'b0` / `1'b1`, ou `16'h0000` / `16'hFFFF` num barramento |

A única coisa extra é a linha `wire nsel, a1, a2;`. O HDL cria os fios internos ao usá-los; o Verilog exige declará-los.

O único chip que você não traduz é o `Nand`, que era primitivo no curso e vira uma linha:

```verilog
module Nand(input a, input b, output out); assign out = ~(a & b); endmodule
```

## 3.2. Onde deixa de ser só substituição (exemplos dos seus arquivos)

**1. Largura dos fios internos.** No seu `ALU.hdl`, `out=xMux` não diz que `xMux` tem 16 bits. Isso vem da declaração `OUT out[16]` dentro do `Mux4Way16.hdl`, então é preciso abrir outro arquivo para saber.

**2. Entradas não ligadas valem 0.** Na sua ALU:
```
Mux4Way16(a=x, b[15]=false, c=negateXInput, d[0..15]=true, sel[1]=nx, sel[0]=zx, out=xMux);
```
`b[15]=false` só funciona porque, no HDL, os bits de `b` que ficaram sem ligação valem 0. No Verilog eles ficariam flutuando (`z`), então é preciso escrever o valor inteiro. E os `sel[1]=…, sel[0]=…` separados viram uma concatenação:
```verilog
Mux4Way16 u1(.a(x), .b(16'h0000), .c(negateXInput), .d(16'hFFFF), .sel({nx, zx}), .out(xMux));
```

**3. Fatia no pino do chip.** `Mux16(..., out[0..7]=outroOut1)` liga só parte do pino `out`. O Verilog liga o pino inteiro, então é preciso um fio intermediário:
```verilog
wire [15:0] t1;  Mux16 u7(.a(outLevel2), .b(negateOutLevel2), .sel(no), .out(t1));
wire [7:0] outroOut1 = t1[7:0];
```
Aparte: no HDL dava para fazer isso num só `Mux16`, com `out=out, out[0..7]=outroOut1, out[8..15]=outroOut2, out[15]=out15Bit`. Os seus 4 `Mux16` iguais funcionam, só são redundantes. O Yosys os junta na síntese.

**4. Uma saída ligada a dois nomes.** No seu `Bit.hdl`, `DFF(in=outMux, out=outDFF, out=out);` vira um fio mais um `assign`:
```verilog
DFF u1(.clk(clk), .in(outMux), .out(outDFF));
assign out = outDFF;
```

**5. O clock invisível.** Esta é a maior diferença. No HDL o `DFF` não tem pino de clock: o simulador cuida disso. No Verilog, todo chip que tem um `DFF` dentro, direta ou indiretamente, precisa receber uma porta `clk` e repassá-la. Isso vale para `Bit`, `Register`, `PC`, `RAM8`… e `CPU`. No nosso esquema de 2 clocks os registradores também precisam de um `ce` (só gravam na fase 1), que entra pelo mesmo caminho. O `DFF` é o segundo primitivo:
```verilog
module DFF(input clk, input ce, input in, output reg out = 0);
    always @(posedge clk) if (ce) out <= in;
endmodule
```

## 3.3. O que o tradutor faria

1. Lê todos os seus `.hdl` e monta uma tabela com os pinos e as larguras de cada chip.
2. Aplica a tabela de substituições acima.
3. Resolve os pontos 1 a 4 consultando a tabela.
4. Descobre quais chips contêm `DFF` e adiciona `clk`/`ce` a eles.
5. Gera um `.v` por chip, mais o `Nand` e o `DFF`.
6. Liga o resultado ao que já existe: sua `CPU` no lugar da minha, e as memórias em BSRAM.

Depois os mesmos testes oficiais conferem tudo. Também dá para rodar os `.tst` dos projetos 1 a 3 contra cada chip traduzido.

## 3.4. Minha sugestão

Como o objetivo é entender, traduza à mão o `Mux`, o `Bit` e a `ALU`: cobrem todas as regras acima. Eu verifico cada um com os `.tst` do curso. Quando as regras estiverem claras, eu escrevo o tradutor para os outros ~30 arquivos, já que repetir à mão vira trabalho braçal. Prefere assim, ou quer que eu faça tudo automático direto?

# 4. Como ficou a arquitetura da memória final que vai pro FPGA Tang 9K?
Vou montar o quadro completo, do maior para o menor nível de detalhe.

## 4.1. Visão geral: o que existe dentro do chip

```
                     Tang Nano 9K (GW1NR-9)
 ┌──────────────────────────────────────────────────────────────────┐
 │                                                                  │
 │   BSRAM (blocos de memória prontos)      lógica (LUTs + FFs)     │
 │  ┌────────────────────┐                ┌──────────────────────┐  │
 │  │ ROM   12K × 16     │ ◀── PC ─────── │  sua CPU             │  │
 │  │ 12 blocos          │ ── instrução ▶ │  (A, D, PC = 48 DFFs)│  │
 │  └────────────────────┘                └───────┬──────▲───────┘  │
 │                                       addressM │      │ inM      │
 │                                outM, writeM    ▼      │          │
 │                                ┌─────────────────────────────┐   │
 │                                │  seu Memory.hdl             │   │
 │                                │  (DMux / Mux16: escolhe     │   │
 │                                │   RAM, Screen ou Keyboard)  │   │
 │                                └──┬──────────┬──────────┬────┘   │
 │  ┌────────────────────┐           │          │          │        │
 │  │ RAM    6K × 16     │ ◀─────────┘          │          │        │
 │  │ 6 blocos           │                      │          │        │
 │  └────────────────────┘                      │          │        │
 │  ┌────────────────────┐ porta A (CPU)        │          │        │
 │  │ Screen 8K × 16     │ ◀────────────────────┘          │        │
 │  │ 8 blocos, 2 portas │ porta B (vídeo) ──▶ controlador │        │
 │  └────────────────────┘                     HDMI/LCD    │        │
 │                                             (a fazer)   │        │
 │       registrador KBD (16 FFs) ◀── UART ◀── teclado ────┘        │
 │                                    (a fazer)                     │
 └──────────────────────────────────────────────────────────────────┘
```

São três memórias físicas em BSRAM mais um registrador de teclado. Os registradores A, D e PC não ficam em memória: são flip-flops, montados com o seu `Register` e o seu `PC`.

## 4.2. O mapa de endereços que o programa enxerga

O endereço de dados sai do registrador A e tem 15 bits (0 a 32767). O mapa é o mesmo do curso; só encolheu o que existe fisicamente:

```
 endereço          o que tem lá                      no hardware
 ───────────────── ───────────────────────────────── ──────────────────────────
 0x0000 – 0x17FF   RAM (0 a 6143)                    BSRAM, 6K palavras
   0 –   15          R0–R15 / SP, LCL, ARG, THIS...
  16 –  255          variáveis static
 256 – 2047          pilha
2048 – 6143          heap (era até 16383)
 0x1800 – 0x3FFF   buraco (6144 a 16383)             nada: lê 0, escrita ignorada
 0x4000 – 0x5FFF   Screen (512×256)                  BSRAM, 8K palavras, igual
 0x6000            Keyboard                          registrador de 16 bits
 0x6001 – 0x7FFF   inválido no curso                 no SEU Memory.hdl: leitura
                                                      devolve KBD, escrita cai
                                                      na Screen
```

Também existe um mapa de instruções, separado do de dados, endereçado pelo PC:

```
 PC 0 – 12287      programa (.hack)                  BSRAM, 12K palavras
 PC 12288 – 32767  nada: lê 0 (= instrução @0)       aviso na simulação
```

Como os endereços não mudaram, `SCREEN=16384` e `KBD=24576` continuam valendo, e o assembler e o VM translator não precisam de ajuste. Mudam só dois limites para o software:
- o heap do Jack OS termina em 6143, em vez de 16383 (cerca de 4K palavras em vez de 14K);
- o programa precisa caber em 12K instruções. O Pong, com uns 27K, não cabe.

## 4.3. Como o seu `Memory.hdl` faz o roteamento

Ele funciona exatamente como você escreveu; só os chips de memória por baixo dele mudaram:

```
 address[14] = 0  ──▶  RAM16K (recebe address[0..13])
                        └─ o módulo trocado verifica: endereço < 6144? senão lê 0
 address[14] = 1  ──▶  Screen (recebe address[0..12])
 address[14] = 1 e address[13] = 1  ──▶  saída = Keyboard
```

## 4.4. Como cada memória ocupa os blocos

Cada bloco de BSRAM guarda 18 Kbit. Com palavras de 16 bits, o Yosys fatia cada memória em blocos:

```
 ROM 12K × 16  →  blocos de 2K × 9 bits
                  bits 0–8:  [0–2K][2–4K][4–6K][6–8K][8–10K][10–12K]   6 blocos
                  bits 9–15: [0–2K][2–4K][4–6K][6–8K][8–10K][10–12K]   6 blocos

 RAM 6K × 16   →  blocos de 2K × 9 bits
                  bits 0–8:  [0–2K][2–4K][4–6K]                         3 blocos
                  bits 9–15: [0–2K][2–4K][4–6K]                         3 blocos

 Screen 8K × 16 → blocos de 8K × 2 bits (porta dupla)
                  [b0-1][b2-3][b4-5][b6-7][b8-9][b10-11][b12-13][b14-15] 8 blocos

 total: 12 + 6 + 8 = 26 de 26
```

Na síntese de pior caso deu 25, porque o Yosys encaixou a ROM de forma um pouco mais esperta. De qualquer jeito, a BSRAM fica praticamente toda ocupada, e não sobra espaço para, por exemplo, uma fonte de caracteres em BSRAM.

## 4.5. O tempo de cada instrução: 2 clocks

A BSRAM só entrega o dado depois de uma borda de clock, enquanto as suas RAMs entregavam na hora. Por isso cada instrução foi dividida em duas fases:

```
 clock 27 MHz:  ┌┐  ┌┐  ┌┐  ┌┐  ┌┐
                ┘└──┘└──┘└──┘└──┘└──
 fase:           0   1   0   1   0
                 │   │
                 │   └─ fase 1 (ce=1, "tock"): a CPU já tem instrução e inM;
                 │      A, D e PC atualizam; a RAM ou a Screen grava se writeM
                 └───── fase 0 ("tick"): a ROM lê ROM[PC]; a RAM ou a Screen lê M[A]

 → 13,5 milhões de instruções por segundo
```

A porta B da Screen trabalha à parte, no clock do vídeo. Ela lê a tela continuamente sem atrapalhar a CPU, e é por isso que a Screen ocupa blocos de porta dupla.

## 4.6. O que já existe e o que falta

| Parte                                    | Estado                                                                  |
| ---------------------------------------- | ----------------------------------------------------------------------- |
| ROM, RAM e Screen em BSRAM               | prontas e simuladas                                                     |
| Sua CPU e seu `Memory.hdl` em cima delas | prontos; passam nos testes oficiais                                     |
| Porta de vídeo da Screen                 | pronta; hoje é lida pela janela do simulador                            |
| Controlador HDMI ou LCD lendo essa porta | **falta**                                                               |
| UART → registrador KBD                   | **falta**; hoje a janela do simulador alimenta o KBD                    |
| Gravar o `.hack` na ROM                  | pela síntese (`INIT_FILE`); trocar de programa exige sintetizar de novo |

O último item é uma limitação que ainda não tinha mencionado. Do jeito que está, o programa vai "embutido" no bitstream do FPGA. Uma alternativa futura é carregar o `.hack` pela UART sem sintetizar de novo, mas isso exigiria que a ROM aceitasse escrita durante a carga.