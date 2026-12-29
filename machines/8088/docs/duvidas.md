- [1. O que é a "EU" no processador?](#1-o-que-é-a-eu-no-processador)
  - [1.1. Um exemplo: `ADD AX, [BX]`](#11-um-exemplo-add-ax-bx)
  - [1.2. Por que dividir em duas](#12-por-que-dividir-em-duas)
- [2. Já haviam BIU e EU no 8086?](#2-já-haviam-biu-e-eu-no-8086)
- [3. Como inicio o img do DOS no logisim do meu 8088?](#3-como-inicio-o-img-do-dos-no-logisim-do-meu-8088)
  - [3.1. Para usar o DOS](#31-para-usar-o-dos)
  - [3.2. Para ver o boot começar no Logisim](#32-para-ver-o-boot-começar-no-logisim)
  - [3.3. O que faz sentido rodar no Logisim](#33-o-que-faz-sentido-rodar-no-logisim)
- [4. Como rodo `ola.S` no logisim do 8088?](#4-como-rodo-olas-no-logisim-do-8088)
  - [4.1. Para acompanhar por dentro](#41-para-acompanhar-por-dentro)
  - [4.2. Se você trocou o programa da ROM](#42-se-você-trocou-o-programa-da-rom)
- [5. O que são o PIC e o PIT?](#5-o-que-são-o-pic-e-o-pit)
  - [5.1. PIT](#51-pit)
  - [5.2. PIC](#52-pic)
  - [5.3. Juntos: um pulso do relógio](#53-juntos-um-pulso-do-relógio)
  - [5.4. No seu projeto](#54-no-seu-projeto)

# 1. O que é a "EU" no processador?
**EU** é a *Execution Unit*, a unidade de execução: a metade do processador que **executa as instruções**. A outra metade é a **BIU** (*Bus Interface Unit*), que conversa com a memória e os periféricos.

```
            ┌───────────── CPU ─────────────┐
            │   EU  ◀── fila de bytes ── BIU│ ◀──▶ memória, E/S
            │       ── pedidos de dados ─▶  │
            └───────────────────────────────┘
```

| EU                                           | BIU                                               |
| -------------------------------------------- | ------------------------------------------------- |
| Registradores AX, BX, CX, DX, SI, DI, BP, SP | Registradores de segmento (CS, DS, SS, ES) e o PC |
| ALU e flags                                  | Somador de endereços (segmento × 16 + offset)     |
| Microcódigo, que comanda cada passo          | Fila de instruções e ciclos do barramento (T1–T4) |

## 1.1. Um exemplo: `ADD AX, [BX]`
1. A BIU já buscou os bytes da instrução e os deixou na fila.
2. A EU tira os bytes da fila e descobre que é uma soma com um operando na memória.
3. A EU calcula o offset (o valor de BX) e pede o dado à BIU.
4. A BIU soma o segmento, lê a memória e devolve o valor.
5. A EU soma na ALU, grava em AX e atualiza as flags.

## 1.2. Por que dividir em duas
As duas trabalham ao mesmo tempo: enquanto a EU executa uma instrução, a BIU já busca os bytes das próximas. É uma forma simples de pipeline.

A divisão também explica por que o 8088 saiu quase de graça do 8086. A EU só pede "leia esta palavra" e não sabe se ela veio em um acesso de 16 bits ou em dois de 8. Por isso o `EU.hdl` ficou idêntico, e quase toda a mudança dentro da CPU ficou na BIU e na fila. A exceção foram os dois ajustes no microcódigo, que não vieram do barramento: eram diferenças em relação ao chip real, e valem também para o 8086.

No Hack não existe essa separação: a `CPU.hdl` busca e executa cada instrução no mesmo ciclo.

Para ver no seu projeto, abra `machines/8088/hdl/CPU8088.hdl`: ele tem só duas peças, `BIU` e `EU`. Dentro do `EU.hdl` estão a ALU, os registradores e as ROMs de microcódigo.


# 2. Já haviam BIU e EU no 8086?
Sim. A divisão nasceu com o próprio 8086, em 1978. O 8088 veio em 1979 e a herdou: a Intel manteve a EU e refez a BIU para o barramento de 8 bits.

Os antecessores, 8080 e 8085, não tinham essa separação: em geral buscavam uma instrução, executavam e só então buscavam a próxima, com o barramento parado durante boa parte da execução. No 8086, a BIU aproveita esse tempo para encher a fila.

A separação também permitiu à Intel lançar o 8088 com pouco trabalho: bastou trocar o lado que fala com o barramento.

|     | 8086                                   | 8088                                  |
| --- | -------------------------------------- | ------------------------------------- |
| EU  | 16 bits                                | a mesma                               |
| BIU | barramento de 16 bits, fila de 6 bytes | barramento de 8 bits, fila de 4 bytes |

No seu repositório é igual: `machines/8086/hdl/CPU8086.hdl` já era formado por `BIU` e `EU`, e o 8088 partiu dele. Para ver o que mudou na BIU, rode na raiz do repositório:

```sh
diff -u machines/8086/hdl/BIU.hdl machines/8088/hdl/BIU.hdl
```

O mesmo comando com `EU.hdl` não mostra nada, porque os arquivos são idênticos.

# 3. Como inicio o img do DOS no logisim do meu 8088?
Dá para montar, mas não vale a pena esperar: no Logisim, o DOS 6.22 levaria uns **2 dias e meio** até o `A:\>`. Medi agora, sem a janela, e o seu 8088 roda a cerca de **60 clocks por segundo**. Com a interface aberta, pode ser mais lento.

| Até aparecer         | Clocks       | No Logisim | No Verilator   |
| -------------------- | ------------ | ---------- | -------------- |
| Mensagem da BIOS     | 194 mil      | ~55 min    | ~1 s           |
| `Starting MS-DOS...` | 1,5 milhão   | ~7 h       | ~10 s          |
| `A>` do DOS 2.0      | 5,4 milhões  | ~25 h      | menos de 1 min |
| `A:\>` do DOS 6.22   | 12,5 milhões | ~58 h      | ~1 min         |

## 3.1. Para usar o DOS
No Verilator, que simula os mesmos chips, a partir de `machines/8088`:

```sh
cp ../../third_party/Dos6.22.img build/dos622.img    # o DOS grava no arquivo
python3 tools/roda.py sw/bios.S --disco build/dos622.img --teclado --intervalo 20000
```

Ctrl+] encerra.

## 3.2. Para ver o boot começar no Logisim
1. Gere os dois arquivos de memória:
   ```sh
   python3 tools/disco_logisim.py sw/bios.bin build/bios.hex
   python3 tools/disco_logisim.py ../../third_party/Dos6.22.img build/dos622.hex
   ```
   Se o Logisim não enxergar a pasta, copie os dois para `~/snap/logisim-evolution/common/`.
2. Abra `logisim/computador8088.circ` no circuito `Computer8088`.
3. **BIOS:** entre em `Memory8088` e depois em `ROM32K`. Clique com o botão direito na ROM, escolha *Load Image* e abra `bios.hex`.
4. **Disco:** volte ao `Computer8088`, entre em `IDE` e depois em `Disk`. Na RAM, *Load Image* com `dos622.hex`. Entre pelos blocos, não pela lista lateral, para carregar a memória desta máquina.
5. **Reset:** com a ferramenta da mãozinha, ponha `reset` em 1, dê alguns Ctrl+T e volte para 0. Sem isso, a CPU não começa na BIOS.
6. Escolha a maior frequência no menu *Simulate* e ligue o clock com Ctrl+K. O texto sai no terminal, embaixo do circuito.

Não use *Reset Simulation* depois do passo 4, porque ele apaga o disco carregado na RAM.

## 3.3. O que faz sentido rodar no Logisim
O `ola.S`, que já está na ROM, calcula 6 × 7 e imprime `*` em segundos. Rodei agora no Logisim e funcionou: foi o primeiro teste do computador inteiro lá, que ontem tinha ficado pendente. O `primos.S` também roda, com o primeiro número em menos de 1 minuto. O disco e a BIOS eu ainda não vi funcionando no Logisim, só no Verilator.

# 4. Como rodo `ola.S` no logisim do 8088?

O programa já está gravado na ROM do circuito, então é só dar o reset e ligar o clock.

1. Abra `machines/8088/logisim/computador8088.circ`. O circuito `Computer8088` deve aparecer; se não, dê dois cliques nele na lista à esquerda.
2. Escolha a ferramenta da mãozinha (Ctrl+1).
3. Clique no pino **`reset`**, no canto superior esquerdo, para ele virar **1**.
4. Aperte **Ctrl+T** quatro vezes. Cada uma é meio clock, então são dois clocks completos.
5. Clique de novo no `reset`, para voltar a **0**.
6. No menu *Simulate*, escolha a maior frequência de *Auto-Tick* e ligue o clock com **Ctrl+K**.
7. Role até a parte de baixo do circuito, onde fica o terminal da serial. Em alguns segundos aparece:

   ```
   *
   ```

O `*` é o 42 em ASCII, o resultado de 6 × 7. Depois disso o programa executa `HLT` e a CPU para. Desligue o clock com Ctrl+K.

**Para rodar de novo**, use *Reset Simulation* (Ctrl+R) e repita a partir do passo 3. Aqui não há problema, porque o programa está na ROM e não se perde.

## 4.1. Para acompanhar por dentro
Em vez do Ctrl+K, avance com Ctrl+T e observe os fios. Para entrar num bloco, clique nele com o botão direito e escolha *View*:
- `CPU8088` → `BIU`: a fila enchendo, um byte por vez.
- `CPU8088` → `EU`: o microcódigo executando o `MUL`.

## 4.2. Se você trocou o programa da ROM
Entre em `Memory8088` → `ROM32K`, clique na ROM com o botão direito, escolha *Load Image* e abra `sw/ola.logisim.hex`. Para os números primos, use `sw/primos.logisim.hex`, que leva quase 1 minuto até o primeiro número.

# 5. O que são o PIC e o PIT?
São dois chips auxiliares do PC, que ficam **fora** da CPU:

- **PIT** (*Programmable Interval Timer*, Intel 8253): o **temporizador**. Avisa de tempos em tempos.
- **PIC** (*Programmable Interrupt Controller*, Intel 8259): o **controlador de interrupções**. Recebe os avisos dos dispositivos e os repassa à CPU, um de cada vez.

```
 PIT (tempo) ──IRQ0──▶ ┌─────┐
 teclado ──────IRQ1──▶ │ PIC │ ──INTR──▶ CPU
 serial ───────IRQ4──▶ └─────┘ ◀──INTA──
```

(No seu projeto, o teclado na IRQ1 só existe na versão da placa.)

## 5.1. PIT
É um contador que desce até zero, gera um pulso e recomeça. No PC ele conta a 1,193182 MHz. Com o valor máximo, 65.536, dá **18,2 pulsos por segundo**, e é com eles que o DOS mantém a hora.

## 5.2. PIC

A CPU tem um só pino para interrupções comuns, o `INTR`, mas há vários dispositivos. O PIC:
1. guarda quem pediu atenção;
2. escolhe o mais prioritário (o menor número de IRQ vence);
3. avisa a CPU pelo `INTR`;
4. quando ela responde com `INTA`, entrega o número da interrupção.

Ele também pode ignorar dispositivos, pela máscara na porta 21h.

OBS: É diferente do microcontrolador programável (ex: PIC16F877A): nesse último o nome vem de Peripheral Interface Controller.

## 5.3. Juntos: um pulso do relógio
1. O PIT chega a zero e aciona a IRQ0.
2. O PIC liga o `INTR`.
3. A CPU termina a instrução atual, responde com `INTA` e recebe o número **8**.
4. Ela guarda onde estava e executa a rotina da INT 8, que soma 1 ao contador de tempo da BIOS.
5. A rotina avisa o PIC que acabou, com um `OUT` na porta 20h (o EOI), e a CPU volta ao que fazia.

Sem isso, o programa teria de ficar perguntando a cada dispositivo se há novidade (*polling*). É o que se faz no Hack, que não tem interrupções: o programa lê o teclado num laço.

## 5.4. No seu projeto

| Chip | Arquivo           | Portas  |
| ---- | ----------------- | ------- |
| PIC  | `hdl/PIC8259.hdl` | 20h–21h |
| PIT  | `hdl/PIT8253.hdl` | 40h–43h |

São versões simplificadas: o PIT, por exemplo, só tem o canal 0. Para vê-los funcionando, rode `python3 tools/roda.py sw/monitor.S --digita 'oi\r'` em `machines/8088`. O número em `ticks` é quantas vezes o PIT interrompeu a CPU.
