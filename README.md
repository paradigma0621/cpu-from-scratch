# cpu-from-scratch

Notas, HDL e roteiros de execução dos meus estudos construindo CPUs do zero:
Hack (nand2tetris), Intel 8086, Intel 8088 e outras. Simulação, circuitos Logisim e FPGA
(Tang Nano 9K).

## Máquinas

| Máquina | Pasta | Hardware | Status |
|---|---|---|---|
| Hack (nand2tetris) | [`machines/hack`](machines/hack) | HDL do curso, Verilog (Tang Nano 9K), Logisim | projetos 1–5 concluídos; roda simulado e na placa |
| Intel 8086 | [`machines/8086`](machines/8086) | HDL do curso (sobre as portas do Hack), microcódigo, Verilog (simulado), Logisim | ISA completa, validada com a SingleStepTests; FPGA pendente |
| Intel 8088 | [`machines/8088`](machines/8088) | a do 8086 com barramento de 8 bits: HDL do curso, microcódigo, Verilog (simulado, com versão para a Tang Nano 9K), Logisim | validada com a SingleStepTests de um 8088 real; dá boot no DOS 6.22 na simulação; falta testar na placa |
| 8088-Minix1 | [`machines/8088-Minix1`](machines/8088-Minix1) | o 8088 com os chips de um IBM PC (disquete NEC 765, DMA, vídeo CGA, teclado): HDL do curso, Verilog (simulado) | dá boot no MINIX 1.1 original e compila C dentro dele; sem versão para placa |

Cada máquina tem um `README.md` (o que é, como está construída, status) e um
`RUNBOOK.md` (passo a passo para testar, simular e rodar).

## Estrutura

```
.
├── README.md            este arquivo
├── docs/
│   ├── concepts/        notas que valem para várias máquinas (ALU, memória, microcódigo…)
│   └── toolchain/       instalação e versões das ferramentas (OSS CAD Suite, Logisim, Java…)
├── machines/
│   └── <máquina>/
│       ├── README.md    visão geral, arquitetura, decisões de projeto, status
│       ├── RUNBOOK.md   como testar, simular e executar, do zero
│       ├── notes/       notas de estudo específicas da máquina
│       └── …            hdl/, fpga/, logisim/, programs/, tools/… conforme a máquina
├── templates/           modelos de README e RUNBOOK para uma máquina nova
└── third_party/         material de terceiros: fica FORA do git (ver abaixo)
```

## Convenções

- **Pastas** em inglês, minúsculas, com hífen (`concepts`, `tang-nano-9k`).
  **Conteúdo** das notas em português.
- **Notas transversais** vão em `docs/concepts/`; a nota de uma máquina pode
  apontar para lá em vez de repetir a explicação.
- **Commits** em inglês, curtos, com a máquina como prefixo:
  `hack: add ALU tests`, `8086: microcode for MOV`, `docs: toolchain setup`.
- **Tags** para marcos: `hack-p5` (projeto 5 concluído), `hack-fpga-board`,
  `8086-fetch`…

## Adicionar uma máquina nova

1. `mkdir machines/<nome>` e copie `templates/MACHINE_README.md` e
   `templates/RUNBOOK.md` para dentro dela.
2. Acrescente a máquina à tabela acima.
3. Se ela pedir uma ferramenta nova, registre em `docs/toolchain/`.

## O que não está no repositório

Livros, PDFs de cursos e ferramentas grandes (como a OSS CAD Suite, com 750 MB)
não são versionados, seja por direitos autorais, seja por tamanho. Eles ficam em
`third_party/`, que o `.gitignore` exclui. O que cada um é e onde baixar está
em [`third_party/README.md`](third_party/README.md) e em
[`docs/toolchain/`](docs/toolchain/README.md).
