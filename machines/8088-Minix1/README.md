# 8088-Minix1

Uma máquina feita para um só sistema: o **MINIX 1.1**, de Andrew Tanenbaum (1987), o do
livro *Operating Systems: Design and Implementation*. A CPU é o 8088 de
[`../8088`](../8088), construído a partir de Nands com a HDL do nand2tetris. Em volta dela
estão os chips que o MINIX espera achar num IBM PC.

Os disquetes são os originais, **sem um byte mudado**.

```
Booting MINIX 1.1
...
Memory size = 640K     MINIX = 89K     RAM disk = 240K     Available = 311K
...
login: root
Password:
# cat /usr/include/stdio.h | grep define | sort | wc -l
     29
```

## O que há de novo

Só o que muda em relação ao `../8088` fica nesta pasta:

| Chip | O que é |
|---|---|
| [`FDC765`](hdl/FDC765.hdl) | controladora de disquete, um subconjunto do NEC 765, no lugar do disco IDE |
| [`DMA8237`](hdl/DMA8237.hdl) | leva os bytes do disquete para a memória sem a CPU (só o canal 2) |
| [`PortasPC`](hdl/PortasPC.hdl) | teclado e vídeo do CGA; veio de `../8088/tang9k` e ganhou a porta 61h |
| [`ComputerMinix`](hdl/ComputerMinix.hdl) | o computador inteiro |

A CPU, a memória, o 8259, o 8253 e a serial vêm de `../8088/hdl`; as portas lógicas, dos
projetos 1 a 3 de [`../hack`](../hack). A máquina toda tem cerca de 63 mil Nands, fora a
memória e os flip-flops.

[`docs/portas.md`](docs/portas.md) compara, porta por porta, o que o MINIX acessa com o que
o 8088 já tinha, e conta por que mudar a máquina em vez do MINIX.

## Pastas

- `hdl/`: os chips novos e os testes deles (`.tst`/`.cmp`)
- `sw/bios.S`: a BIOS, só com o que o boot do MINIX usa
- `sim/`: tela, teclado e troca de disquetes no Verilator; `rapido.v` são versões rápidas
  das portas básicas
- `roteiros/`: o que digitar no MINIX e o que esperar de volta
- `testes/`: os modelos em Python que geram os `.tst`
- `tools/`: baixar os disquetes, ligar a máquina, testar

Como rodar: [`RUNBOOK.md`](RUNBOOK.md).

## Status

- [x] Chips novos com `.tst`/`.cmp`, no simulador oficial (HardwareSimulator) e no iverilog
- [x] Dá boot nos disquetes originais do MINIX 1.1, até o `login:`
- [x] Comandos, pipes, troca de disquetes; o que se grava no disquete foi lido de volta
      por um programa fora do MINIX
- [x] Compila (`cc`) e roda um programa em C dentro do MINIX
- [x] Passa na bateria de testes do próprio MINIX, do teste 0 ao 11
- [x] As peças rápidas de `sim/rapido.v` dão a mesma saída que as portas, clock a clock
- [ ] Circuito no Logisim
- [ ] FPGA: versão para a Tang Nano 9K

## Limites

- Simplificações do disquete: só 360 KB, sem motor, sem formatar trilhas.
- Sem impressora, sem disco rígido e sem som.
- As fontes do MINIX (disquetes 5 a 8) estão à mão, mas recompilar o núcleo dentro dele
  ainda não foi tentado.
