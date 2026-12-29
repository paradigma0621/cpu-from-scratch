# Explique o básico sobre IRQ
**IRQ** é um pedido de atenção que um dispositivo faz ao processador: "tenho algo para você, pode me atender?"

## Uma comparação
Você está lendo um livro e a campainha toca:

1. Marca a página.
2. Atende a porta.
3. Volta a ler de onde parou.

| Na comparação   | No computador                         |
| --------------- | ------------------------------------- |
| Você lendo      | CPU executando um programa            |
| Campainha       | IRQ                                   |
| Marcar a página | Guardar o ponto do programa na pilha  |
| Atender a porta | Executar a rotina daquele dispositivo |
| Voltar a ler    | Instrução `IRET`                      |

Sem campainha, você teria de ir até a porta a cada minuto para ver se chegou alguém. A IRQ existe para evitar isso: a CPU trabalha em paz e só para quando há motivo.

## Por que há um número
Cada dispositivo tem a sua "campainha", para a CPU saber quem chamou. No PC original:

- **IRQ0**: relógio
- **IRQ1**: teclado
- **IRQ4**: porta serial

Se duas tocam juntas, a de menor número é atendida primeiro. Quem organiza essa fila é o PIC.

## O que acontece quando você aperta uma tecla
1. O teclado aciona a IRQ1.
2. O PIC avisa a CPU.
3. A CPU termina a instrução atual e guarda onde estava.
4. Ela executa a rotina do teclado, que lê a tecla.
5. Ela volta ao programa, que nem percebeu a pausa.

Tudo isso leva muito menos de um milésimo de segundo.

## Para guardar
**IRQ é o pedido. Interrupção é a CPU parar para atendê-lo.**

Quando isso estiver claro, a resposta anterior mostra o mesmo caminho dentro do seu 8088, com os arquivos e as linhas.

# (Prompt) Explique o que é uma IRQ, usando o meu 8088 (machines/8088) como exemplo.

O que já sei: o PIT gera a IRQ0, o PIC repassa à CPU pelo INTR, e a CPU
responde com INTA e recebe o número da interrupção.

Quero entender:
1. Qual a diferença entre IRQ, interrupção e INT (a instrução)?
2. Por que a IRQ0 vira a INT 8, e não a INT 0?
3. Como a CPU acha a rotina a partir desse número (tabela de vetores)?
4. O que a CPU guarda na pilha, e como o IRET volta ao programa?
5. O que acontece se duas IRQs chegam juntas, ou uma durante a outra?
6. Para que servem o EOI, a máscara do PIC e as instruções CLI e STI?

Siga uma tecla digitada na serial (IRQ4), do UART8250.hdl até a rotina
no sw/monitor.S, citando os arquivos e as linhas.
Termine com um experimento curto que eu possa rodar no roda.py.

# Resposta
Uma **IRQ** (*Interrupt Request*) é um **fio** com que um dispositivo pede atenção à CPU. No seu 8088, a serial usa a IRQ4 e o PIT, a IRQ0.

## 1. IRQ, interrupção e INT
- **IRQ**: o pedido, um sinal elétrico que chega ao PIC.
- **Interrupção**: o que a CPU faz: suspende o programa, executa uma rotina e volta.
- **INT n**: uma instrução que causa a mesma coisa, mas por vontade do programa (`INT 21h` no DOS).

O caminho final é o mesmo. No microcódigo, a IRQ (`irq_intr`, linha 55 do `8086.uasm`) e a instrução (`int_n`, linha 568) saltam para a mesma rotina, `int_comum`. Só muda a origem do número: na IRQ ele vem do PIC, e no `INT`, do próprio programa.

## 2. Por que IRQ0 é INT 8
A Intel reservou os primeiros números para a CPU: 0 é erro de divisão, 1 passo a passo, 2 NMI, 3 breakpoint, 4 overflow. O IBM PC programou o PIC para somar 8: **número = 8 + IRQ**. Num 8259 real essa base é configurável; no seu, ela é fixa (`PIC8259.hdl:77`, onde `a[3]=true` é o 8).

## 3. A tabela de vetores
Ela começa no endereço 0 e tem 4 bytes por interrupção: 2 de IP e 2 de CS. A CPU multiplica o número por 4 (`8086.uasm`, linhas 116–120). Para a IRQ4: 12 × 4 = 48, ou seja, 30h. O monitor preenche essa posição em `monitor.S:37-38`.

## 4. A pilha e o IRET
A CPU empilha **FLAGS, CS e IP**, nessa ordem, e zera IF (linhas 123–126). O `IRET` retira na ordem inversa: IP, CS e FLAGS (linha 574). Como o FLAGS antigo volta, IF também volta a 1. Os outros registradores a rotina salva sozinha, com `push`.

## 5. Duas IRQs
- **Juntas:** vence o menor número. A outra espera no IRR do PIC (`PIC8259.hdl:35-43`).
- **Uma durante a outra:** no seu PIC, a segunda sempre espera o EOI (linhas 32–34). Um 8259 real deixaria uma IRQ mais prioritária furar a fila, se a rotina ligasse IF.
- **A mesma IRQ, duas vezes na espera:** conta como uma, pois o IRR tem só um bit por linha.

## 6. EOI, máscara, CLI e STI

|                     | Onde age      | Efeito                                       |
| ------------------- | ------------- | -------------------------------------------- |
| EOI (`out 20h`)     | PIC           | "Terminei": libera a próxima                 |
| Máscara (`out 21h`) | PIC           | Bloqueia IRQs escolhidas (bit 1 = bloqueada) |
| CLI / STI           | CPU (flag IF) | Ignora / aceita **todas** as IRQs            |

CLI não impede a instrução `INT` nem a NMI.

## O caminho de uma tecla
1. **O byte chega.** `UART8250.hdl:34` guarda o byte, e as linhas 36–39 ligam `dr` ("há dado"). A linha 45 liga `irq`, porque o monitor habilitou isso no IER (`monitor.S:51-53`).
2. **O fio.** `Computer8088.hdl:43` liga `uartIrq` a `irq[4]` do PIC.
3. **O PIC.** Detecta a subida (`PIC8259.hdl:23-25`), anota no IRR (57–61) e liga `intr` (34).
4. **A CPU aceita.** Ela costuma estar parada no `hlt` (`monitor.S:59`). Com IF = 1, acorda (`LoaderLogic.hdl:49-59`). Se estivesse executando, esperaria o fim da instrução.
5. **INTA, duas vezes.** `BIU.hdl:107-108`. No primeiro, o PIC passa o pedido do IRR para o ISR (46–48, 63); no segundo, a CPU lê o vetor **0Ch**, que entra por `Computer8088.hdl:55`.
6. **A CPU salta** para `irq_serial` (`monitor.S:76`).
7. **A rotina** lê o byte (84), o que desliga `dr` e a IRQ. Depois converte para maiúscula (91) e ecoa (92).
8. **Fim.** EOI (102–103), `pop` e `iret` (108). O programa volta ao `jmp ocioso` e dorme de novo.

## Experimento: esquecer o EOI
Em `machines/8088`, crie uma cópia do monitor sem as duas linhas do EOI da serial e compare:

```sh
mkdir -p build/irq
sed '102,103d' sw/monitor.S > build/irq/sem_eoi.S
python3 tools/roda.py sw/monitor.S         --digita 'oi\roi\r'
python3 tools/roda.py build/irq/sem_eoi.S  --digita 'oi\roi\r'
```

Rodei os dois. O normal responde a tudo:

```
> OI
ticks = 0009
> OI
ticks = 000D
```

Sem o EOI, sai só `> O`. A primeira tecla funciona, mas o PIC continua achando que ela está em atendimento e nunca mais chama a CPU, nem para o relógio.

**Antes de rodar, tente prever este:** o que aparece se a máscara da linha 55 do monitor for `0b11111110`?

```sh
sed 's/0b11101110/0b11111110/' sw/monitor.S > build/irq/mascara.S
python3 tools/roda.py build/irq/mascara.S --digita 'oi\roi\r'
```