# Intel 8086: como rodar

Todos os comandos partem de `machines/8086/`.

## 1. Pré-requisitos

- Python 3.
- Java 11+ para o simulador do curso, que fica em
  [`../hack/tools`](../hack/tools).
- OSS CAD Suite (iverilog), a mesma do Hack no FPGA.
- GNU binutils (`as`, `ld`, `objcopy`) com suporte a i386, para montar
  programas.
- Graphviz (`dot`), só para redesenhar o diagrama de hierarquia.

Os scripts também usam dois arquivos do Hack: os `.hdl` dos projetos 1–3
(`../hack/projects`) e o tradutor `../hack/fpga/tools/hdl2v.py`.

Detalhes de instalação em [`docs/toolchain/`](../../docs/toolchain/README.md).

## 2. Testar os chips

```sh
python3 tools/testa.py               # simulador oficial + iverilog
python3 tools/testa.py --java        # só o simulador oficial
python3 tools/testa.py --verilog     # só o iverilog
python3 tools/testa.py ALU8086 PIC   # só os chips cujo nome bate com o filtro
```

Resultado esperado: os 74 testes passam nos dois simuladores.

Na interface gráfica: abra qualquer `hdl/*.hdl` no HardwareSimulator
(`bash ../hack/tools/HardwareSimulator.sh`) e rode o `.tst` correspondente.
O teste do computador inteiro é `hdl/ComputerOla.tst`: ele carrega `ola.hack` na
ROM, calcula 6×7 com `MUL` e confere o resultado enviado pela serial.

## 3. Conferir a CPU contra a SingleStepTests

A amostra da suíte fica em `testes/sst/`. Se a pasta estiver vazia, baixe-a:

```sh
python3 tools/baixa_sst.py           # ~400 testes por opcode
```

Depois rode:

```sh
python3 tools/sst.py -n 50           # 50 testes por opcode (~2 min)
python3 tools/sst.py -v F6.7 27      # só alguns opcodes, com detalhes das falhas
```

O log completo da última rodada grande fica em `build/sst_completo.log`.

## 4. Rodar o computador com um programa

```sh
python3 tools/roda.py sw/monitor.S --digita 'ola, 8086!\r'
```

O monitor imprime uma mensagem pela serial, ecoa em maiúsculas o que se digita
(interrupção IRQ4 → 8259 → INT 0Ch) e, no Enter, mostra quantas interrupções do
temporizador (IRQ0) já ocorreram:

```
Computador 8086 em HDL (nand2tetris)
> OLA, 8086!
ticks = 001A
>
```

Outras opções do `roda.py`: `--ciclos N`, `--intervalo N` (clocks entre bytes
digitados) e `--inicio N`.

## 5. Escrever um programa

Use `.code16` e `.arch i8086` (GNU as, sintaxe Intel ou AT&T). O programa fica
na ROM em F000:0000; o vetor de reset em F000:FFF0 é preenchido
automaticamente. Veja `sw/monitor.S`.

```sh
python3 tools/monta.py sw/meu.S      # gera sw/meu.bin e sw/meu.hack
```

## 6. Mudar o microcódigo

```sh
$EDITOR microcodigo/8086.uasm
python3 tools/uasm.py                # regera as 4 ROMs em hdl/ e o 8086.lst
python3 tools/sst.py                 # confere que nada quebrou
```

## 7. Outras tarefas

```sh
python3 tools/gera_verilog.py        # só traduz o HDL para build/gen/
python3 tools/diagrama.py            # redesenha docs/hierarquia.png/.svg
```

## 8. Problemas conhecidos

| Sintoma | Causa | Solução |
|---|---|---|
| `sst.py` não encontra testes | `testes/sst/` vazio | `python3 tools/baixa_sst.py` |
