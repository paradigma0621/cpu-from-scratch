  # Do `.S` ao `.bin`, e por que o `.bin` roda no QEMU

O `.bin` gerado por `tools/monta.py` não é um programa do Linux: não tem
cabeçalho ELF, é código de 16 bits em modo real e acessa as portas de E/S
direto. É a **ROM de uma máquina sem sistema operacional**, ou seja, o programa
faz o papel da BIOS. Como o Computador 8086 segue as mesmas convenções de um PC,
o QEMU consegue usar esse arquivo como a BIOS de um PC emulado.

```sh
python3 tools/monta.py sw/primos.S              # gera sw/primos.bin
qemu-system-i386 -bios sw/primos.bin -nographic # Ctrl+A e depois X para sair
```

```
Primos ate 100:
2 3 5 7 11 13 17 19 23 29 31 37 41 43 47 53 59 61 67 71 73 79 83 89 97
Total: 25 primos.
```

## 1. O que o `monta.py` faz

Ele roda três programas do GNU binutils e depois ajusta a imagem em Python:

```sh
as --32 -o p.o sw/meu.S                    # monta: fonte -> objeto ELF
ld -m elf_i386 -Ttext=0 -e 0 -o p.elf p.o  # liga: código a partir do endereço 0
objcopy -O binary -j .text p.elf p.bin     # extrai só os bytes do código
```

| Passo | Por quê |
|---|---|
| `as --32` | O GNU as não tem um modo só de 16 bits; ele monta como i386 e o `.code16` no fonte faz gerar código de 16 bits. |
| `.arch i8086,nojumps` (no fonte) | Faz o montador **recusar** instruções que o 8086 não tem (`push imm`, `shl reg, 3`, registradores de 32 bits...). `nojumps` impede que um `jcc` longe demais vire a forma de 386 (`0F 8x`). |
| `-Ttext=0` | Os rótulos ficam relativos ao início da ROM. Como o código roda com `CS = F000` e o 1º byte da ROM é F000:0000, `offset msg` dá o endereço certo dentro de `CS`. |
| `-e 0` | Ponto de entrada em 0; só evita o aviso do `ld` sobre a falta de `_start`. |
| `objcopy -O binary -j .text` | Joga fora o cabeçalho ELF, as tabelas de símbolos etc. Sobra só o código e as strings, exatamente como ficam na memória. |
| Completar com zeros até 64 KB | A ROM ocupa F0000–FFFFF inteira, e o byte *i* do arquivo vai para o endereço F0000 + *i*. |
| `EA 00 00 00 F0` em `FFF0` | O **vetor de reset**: `jmp far F000:0000`. Só é escrito se o programa não chegar até ali. |

Para ver o código de máquina, rode os três comandos à mão e depois
`objdump -d -M i8086,intel p.elf`.

## 2. Por que o QEMU executa esse arquivo

Nada aqui é específico do QEMU. São convenções do **PC IBM**, herdadas do
próprio 8086, que o Computador 8086 deste repositório também segue.

### 2.1 O reset começa 16 bytes antes do fim do 1º megabyte

Ao ser ligado, o 8086 começa com `CS = FFFF` e `IP = 0000`: a primeira
instrução é lida em **FFFF0**, 16 bytes antes do fim do espaço de 1 MB. Por isso
a ROM tem que ficar **no topo da memória**, e em FFFF0 só cabe um salto para
o começo dela. O `jmp far F000:0000` é exatamente o que uma BIOS real faz (a do
PC IBM tem `jmp far F000:E05B`).

Nas CPUs a partir do 386, que é o que o QEMU emula, o reset é um pouco
diferente: `CS = F000`, mas com base escondida `FFFF0000`, e `IP = FFF0`. A
primeira busca é em **FFFFFFF0**, 16 bytes antes do fim dos 4 GB. O primeiro
salto *far* recarrega `CS` e cai de volta no primeiro megabyte, como no 8086.
O traço do QEMU (`-d in_asm`) mostra isso:

```
0xfffffff0:  ea 00 00 00 f0        jmp far F000:0000
0x000f0000:  fa 31 c0 8e d8 ...    cli; xor ax,ax; mov ds,ax ...
```

### 2.2 O QEMU mapeia o `-bios` no topo, duas vezes

O QEMU põe o arquivo **alinhado pelo fim** em dois lugares (`info mtree` no
monitor do QEMU):

```
00000000ffff0000-00000000ffffffff : pc.bios                  (topo dos 4 GB)
00000000000f0000-00000000000fffff : alias isa-bios @pc.bios  (topo do 1º MB)
```

O primeiro serve para o reset do 386, o segundo para o código que roda depois
do salto. Daí saem duas regras, conferidas na prática:

- **O tamanho tem que ser múltiplo de 64 KB.** Um arquivo de 32 KB ou de
  40 KB é recusado com `could not load PC BIOS`.
- **O vetor de reset é o fim do arquivo.** Um arquivo de 128 KB com o programa
  no começo não imprime nada: o reset cai nos últimos bytes, que são zeros.

O `.bin` do `monta.py` tem exatamente 64 KB, com o código no começo e o salto
em FFF0, então cai em F0000–FFFFF nas duas máquinas.

### 2.3 O código é de modo real, e toda CPU x86 começa em modo real

Um processador x86 moderno liga em **modo real**, compatível com o 8086:
endereço = segmento × 16 + offset, registradores de 16 bits, mesmas
codificações de instrução. Como o `.arch i8086` garante que o programa só usa
instruções do 8086, ele roda igual no 386+ do QEMU.

### 2.4 A serial é a COM1 do PC

A UART8250 deste computador fica nas mesmas portas da COM1 de um PC, e o
QEMU emula uma 16550, compatível com a 8250:

| Porta | Registrador | Uso no programa |
|---|---|---|
| 3F8h | THR (escrita) / RBR (leitura) | `out dx, al` envia um byte; `in al, dx` lê o recebido |
| 3F9h | IER | liga a interrupção de recepção (IRQ4) |
| 3FDh | LSR | bit 5 (THRE) = 1: o transmissor está livre |

O `putc` dos programas espera o THRE e escreve em 3F8h, o que funciona nos
dois. Não é preciso programar o baud rate: aqui a UART não tem divisor, e no
QEMU a serial é ligada a um arquivo ou ao terminal, onde a velocidade não
importa. Num PC de verdade seria preciso.

`-nographic` liga a COM1 ao terminal (e o monitor do QEMU ao **Ctrl+A**). Para
mandar a saída para um arquivo, ou quando a saída do QEMU vai por um pipe, use
`-display none -serial file:saida.txt`.

### 2.5 O programa é a BIOS, então não há BIOS

Como o seu `.bin` substitui a BIOS, ninguém prepara a máquina antes dele:

- **Não existem serviços da BIOS.** `int 10h`, `int 13h`, `int 16h` não fazem
  nada útil, porque a tabela de vetores (0000:0000–03FF) está zerada. Toda E/S é
  feita por `in`/`out`.
- **A pilha é responsabilidade do programa.** `SS:SP` começa indefinido, por
  isso os programas fazem `mov ss, ax` / `mov sp, 0x7C00` antes de qualquer
  `call`.
- **`DS` aponta para a RAM, e as strings estão na ROM.** Por isso `puts` usa
  `cs lodsb`, que lê de `CS:SI`.
- **`hlt` com `cli` para de vez.** O programa termina, mas o QEMU continua
  aberto; saia com Ctrl+A X.

## 3. Onde o QEMU e o Computador 8086 diferem

O QEMU é um PC de verdade, não o seu hardware. Ele serve para acertar o
programa rápido; depois confirme com `tools/roda.py`, que executa as suas
portas lógicas.

| Assunto | Computador 8086 | PC do QEMU |
|---|---|---|
| RAM | 00000–EFFFF (960 KB) | 00000–9FFFF (640 KB); A0000–BFFFF é vídeo, C0000–EFFFF são ROMs de placas |
| PIC 8259 (20h–21h) | simplificado: 21h é a máscara, 20h é o EOI, sem ICW | completo: precisa da inicialização ICW1–ICW4; sem ela, as interrupções não chegam como o programa espera |
| PIT 8253 (40h–43h) | só o canal 0, contando clocks da CPU | 3 canais, contando a 1,193 MHz |
| CPU | 8086 | 386 ou mais nova em modo real: o comportamento muda em `push sp`, em contagens de shift (mascaradas em 5 bits a partir do 186), nos opcodes que não existem no 8086 e nos flags "indefinidos" |

Consequências práticas:

- Programas só com a serial por *polling*, como `ola.S` e `primos.S`, rodam
  iguais nos dois.
- O `monitor.S`, que depende de interrupções do PIC e do PIT, não funciona no
  QEMU como está.
- Para um programa rodar nos dois, use RAM só abaixo de A0000.

## 4. Depurar no QEMU com o gdb

```sh
qemu-system-i386 -bios sw/meu.bin -nographic -s -S   # -S: começa parado; -s: gdb na porta 1234
```

Em outro terminal:

```
gdb -ex 'set architecture i8086' -ex 'target remote :1234'
(gdb) break *0xf0000      # endereço linear: F000:0000
(gdb) continue
(gdb) x/5i $cs*16+$eip    # próximas instruções
(gdb) info registers
(gdb) stepi
```

Para ver o que o QEMU executou sem o gdb:
`qemu-system-i386 -bios sw/meu.bin -display none -serial stdio -d in_asm -D traco.log`.
