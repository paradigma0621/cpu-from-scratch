# agora vamos conversar sobre a possibilidade de criar um projeto pro meu tang 9k que use a machine do 8086. Quero que haja espaço de 2MB para eu gravar a img do Dos6.22.img

**Dá para fazer, e os 2 MB cabem.** Medi o circuito e testei o DOS 6.22 na sua máquina, sem alterar nada no projeto.

## O que já está provado
- **O DOS 6.22 roda no seu 8086.** Com a sua BIOS e uma cópia da imagem, ele chegou ao `A:\>` na simulação do seu HDL. No QEMU, também rodei `ver` e `mem`, que mostrou 575 KB livres.
- **O circuito cabe.** CPU e periféricos somam cerca de 3.900 LUTs, 45% do chip. O vídeo HDMI e o controlador de memória ainda entram nessa conta.
- **Velocidade:** a CPU alcança uns 21 MHz. Eu rodaria a cerca de 12 MHz, mais que os 4,77 MHz do PC original.

## Onde fica cada coisa

| Conteúdo                    | Tamanho              | Lugar                             |
| --------------------------- | -------------------- | --------------------------------- |
| Imagem do disco, permanente | **2 MB**             | flash SPI externa da placa (4 MB) |
| Cópia de trabalho do disco  | 2 MB                 | PSRAM (8 MB, apaga ao desligar)   |
| RAM do 8086                 | 960 KB               | PSRAM                             |
| BIOS                        | menos de 2 KB usados | BSRAM                             |

Ao ligar, a placa copiaria os 2 MB da flash para a PSRAM, e o seu IDE leria dali. A imagem tem 1,44 MB. O DOS só enxerga os 2 MB inteiros se criarmos uma imagem maior.

A imagem seria gravada pelo USB com o `openFPGALoader`, sem refazer o bitstream. Ainda preciso confirmar isso na placa.

## Riscos
1. **PSRAM (o maior):** a toolchain aberta conhece os pinos, mas o controlador precisa ser escrito e testado na placa. A sua CPU já aceita estados de espera (`ready`), o que ajuda bastante.
2. **Gravações do DOS:** precisam voltar da PSRAM para a flash, que apaga em blocos de 4 KB e se desgasta. Um cartão SD resolveria isso melhor, se você tiver um.
3. **Tela e teclado:** hoje a BIOS usa a serial. O `EDIT` e o `QBASIC` devem precisar de memória de vídeo em B800 e de códigos de tecla que ela ainda não fornece.

## Ordem que eu seguiria
1. Testar só a PSRAM e a flash na placa.
2. Dar boot no DOS com o terminal do Ubuntu como tela e teclado.
3. Salvar as gravações do DOS na flash.
4. Pôr texto 80×25 no HDMI e melhorar o teclado, para rodar `EDIT` e `QBASIC`.

## Para decidir
- **As gravações do DOS precisam sobreviver ao desligar?** Sugiro que sim, mas só na etapa 3.
- **Flash ou cartão SD?** Sugiro a flash, que já está na placa e cobre os 2 MB.
- **O HDMI pode ficar para a etapa 4?** Sugiro que sim, para não depurar memória e vídeo ao mesmo tempo.

# Se concordar com as três sugestões, começo pelo teste da PSRAM e da flash. Pode ser? R: Sim
**A etapa 1 está pronta: a PSRAM e a flash funcionam na sua placa, e o DOS 6.22 já está gravado nela.** Era o maior risco do projeto.

## Resultados na placa
- **PSRAM:** zero erros nos 4 MB, em todos os padrões e em 20 varreduras seguidas. Variei bastante a fase do clock e nada falhou, então há boa margem.
- **Velocidade:** cada leitura leva cerca de 240 ns. O 8086 vai precisar de alguns ciclos de espera por acesso.
- **Disco:** a imagem ocupa a área de 2 MB que você pediu, na metade de cima da flash. Copiar os 2 MB para a PSRAM leva 1,8 s, e a cópia saiu idêntica à imagem.

A flash externa não estava vazia: tinha a demo de fábrica da Sipeed nos primeiros 64 KB. Usei só a parte em branco, conferi que a demo continua intacta e guardei uma cópia da flash em `tang9k/backup/` (fora do git).

## O que foi criado
Tudo está em `machines/8086/tang9k/`:

```sh
make prog                    # põe a bancada de teste na placa
make testa                   # testa as memórias
make disco IMG=arquivo.img   # troca a imagem do disco (até 2 MB, ~1 min)
```

O controlador da PSRAM é uma adaptação de um projeto aberto (Apache-2.0), com crédito e licença incluídos. Para funcionar com a toolchain aberta, precisou de correções, que anotei no `README.md`.

A placa está agora com a bancada de teste. Se o projeto HDMI foi gravado só com `make prog`, rode-o de novo em `hack/hdmi_teclado` para voltar a ele. Não fiz commit.

## Etapa 2: o DOS dando boot na placa
Vou ligar o seu 8086 a essas memórias:
- **Memória:** a RAM passa para a PSRAM, com a CPU esperando pelo sinal `ready`. Hoje ele está fixo em `true` no `Computer8086.hdl`.
- **Disco:** o IDE lê da cópia na PSRAM.
- **BIOS:** vai para a memória interna do FPGA.
- **Relógio:** o temporizador ganha um divisor, para a hora do DOS andar certo.
- **Tela e teclado:** o terminal do Ubuntu.

Nessa etapa, o que o DOS gravar some ao desligar; salvar na flash é a etapa 3.

# Posso começar a etapa 2? R: Sim.
**O MS-DOS 6.22 está rodando na sua placa, na CPU 8086 feita com as suas portas Nand.** A placa já está com ele:

```sh
cd machines/8086/tang9k
make terminal    # tela e teclado do DOS; Ctrl+] sai
make prog        # regrava na placa, se desligar
make flash       # deixa permanente: a placa liga direto no DOS
```

O botão S1 deve reiniciar o DOS sem perder o disco; esse eu não pude apertar daqui.

⚠️ **O que o DOS gravar some ao desligar.** Salvar na flash é a etapa 3. O LED 2 acende quando há gravações que vão se perder.

## O que testei na placa
- **Comandos:** `ver`, `mem` (575 KB livres), `dir`, `chkdsk`, `copy` e `del` funcionam.
- **Gravação em disco:** copiei o `COMMAND.COM`, e a cópia executou normalmente.
- **Relógio:** o DOS contou 15,16 s em 15,12 s reais.
- **Folga:** ocupa 57% da lógica. A CPU roda a 13,5 MHz e chegaria a uns 21.

## O que mudou nos seus chips
- **`PIT8253`** ganhou o pino `hold`, para o relógio contar no ritmo do PC.
- **`UART8250`** ganhou o pino `txBusy`, para a BIOS esperar a linha serial.
- **`Computer8086Tang.hdl`** é novo: o seu computador com a memória do lado de fora.

Sem ligar os pinos novos, os dois chips se comportam como antes. Os 75 testes dos chips passam. Também testei a CPU com memória lenta, o que nunca tinha sido feito: os 1.938 casos capturados de um 8086 real passaram.

## Observações
- `EDIT` e `QBASIC` ainda não devem funcionar: precisam da etapa 4 (vídeo e teclado completo).
- O disquete tem só 109 KB livres. Dá para gravar uma imagem maior, de até 2 MB, com `make disco IMG=...`.
- Tirei o `make clean` do Makefile, porque uma checagem de segurança barrou o comando que o criava. Para limpar, apague a pasta `build/` à mão.

Nada foi commitado ainda.

## Próximo passo: já enviada a saída para HDMI?
Não, o projeto do 8086 ainda não envia nada para o HDMI. A tela do DOS aparece só no terminal do Ubuntu, pela USB (`make terminal`). O HDMI é a etapa 4.

O que já sai pelo HDMI é o outro projeto, o do Hack (`hack/hdmi_teclado`). A placa roda um de cada vez.

Dá para reaproveitar boa parte dele: o gerador de sinal 640×480, o codificador TMDS e os pinos já funcionaram no seu monitor. Para o 8086, faltaria:

- **Memória de vídeo:** 4 KB em B8000, onde o DOS e os programas escrevem o texto 80×25. Hoje esse endereço é RAM comum.
- **Gerador de caracteres:** uma fonte na memória interna e a lógica que transforma cada letra e cor em pixels.
- **BIOS (`INT 10h`):** escrever na memória de vídeo, mover o cursor e rolar a tela. Hoje ela só manda o texto para a serial.
- **Clock do vídeo:** 25,2 MHz, gerado pelo segundo PLL do chip, porque o primeiro já está em uso pela memória e pela CPU.

Deve caber: sobram 43% da lógica e 22 dos 26 blocos de memória interna.

O teclado continuaria vindo do Ubuntu pela USB. Para o `EDIT` e o `QBASIC` funcionarem bem, a BIOS também precisa entregar os códigos das setas, F1–F12 e Alt, que hoje ela não fornece.

As etapas 3 e 4 são independentes, então a ordem é sua:
- **HDMI primeiro:** o DOS aparece no monitor, mas as gravações continuam sumindo ao desligar.
- **Gravação na flash primeiro:** o disco passa a ser permanente, mas a tela segue no terminal.

# Eu faria o HDMI primeiro, já que é o que você quer ver, e ele não depende da gravação. Começo por ele? R: Sim
**O 8086 agora envia a tela do DOS pelo HDMI, e a placa já está com essa versão.** Só falta você olhar o monitor: daqui eu confirmo o conteúdo da tela, mas não a imagem chegando nele.

```sh
cd machines/8086/tang9k
make janela      # teclado do DOS numa janela; a tela é o monitor
make terminal    # ou o teclado no próprio terminal (Ctrl+] sai)
make prog        # regrava na placa, se desligar
make flash       # deixa permanente
```

## O que há de novo
- **Vídeo:** texto 80×25 em 16 cores, com cursor, em 640×480. Modos gráficos não existem.
- **Teclado:** setas, F1–F12, Shift, Ctrl e Alt funcionam como num teclado de PC.
- **Print Screen:** manda a tela inteira para o terminal (Ctrl+P no `make terminal`).
- **Chip novo em HDL:** `PortasPC.hdl`, com as portas de vídeo e teclado.
- **BIOS:** vídeo e teclado foram reescritos. Ela continua servindo às simulações antigas.

## O que testei na placa
- Um programa no `QBASIC` rodou certo. Ele leva uns 5 segundos para abrir.
- No editor de texto, escrevi, salvei e li um arquivo de volta, com `ç`.
- O projeto ocupa 65% da lógica, e os tempos fecham com folga.

## ⚠️ O `EDIT` não roda
O `EDIT.EXE` do seu disquete não é o do DOS 6.22, parece ser o do Windows 95. Ele usa instruções do 80186/286 em diante, que o 8086 não tem, e trava a máquina. Para voltar, use Ctrl+Alt+Del (há um botão na janela).

O editor original do DOS 6.22 é o próprio QBASIC, e esse funciona:

```
qbasic /editor arquivo.txt
```

O que o DOS grava ainda some ao desligar, e nada foi commitado.

Se a imagem aparecer bem no monitor, falta só a etapa 3: copiar para a flash as alterações do disco, alguns segundos depois da última gravação, com um LED avisando quando é seguro desligar.

# A imagem apareceu no monitor, e posso começar a etapa 3? R: Sim
**O que o DOS grava agora fica na placa depois de desligar.** Com isso, as quatro etapas do plano estão prontas, e a placa já está com esta versão.

Para ela ligar sozinha no DOS, sem o PC gravar nada antes, falta só um comando seu:

```sh
cd machines/8086/tang9k
make flash       # grava o projeto de forma permanente
```

## Como funciona
Dois segundos depois da última gravação do DOS, o FPGA salva na flash os trechos do disco que mudaram, com o computador rodando. Cada trecho é conferido depois de gravado, com até 3 tentativas.

⚠️ **Só desligue com o LED 2 apagado.** Aceso, ele ainda está salvando. Piscando, a flash recusou uma gravação.

## O que testei
- **Na placa:** criei uma pasta, um texto e uma cópia do `COMMAND.COM`, e recarreguei o FPGA, que relê tudo da flash. O texto estava lá, a cópia executou e o `chkdsk` não achou erros.
- **A flash inteira:** depois de apagar esses arquivos, comparei com a imagem original. Seus arquivos e a parte de fábrica estão intactos.
- **Na simulação:** cobri a flash falhando uma vez, falhando sempre, e o DOS gravando durante o salvamento.

Não testei tirar o cabo de verdade. Vale você fazer uma vez: grave um arquivo, espere o LED 2 apagar e desligue. Se ainda não tiver usado o `make flash`, rode `make prog` ao religar.

## Comandos novos
- `make copia-disco ARQ=meu.img` traz o disco da placa para o PC, com o que o DOS gravou.
- `make disco IMG=arquivo.img` troca o disco. Ele **apaga** o que estiver gravado na placa, então faça a cópia antes.

Depois de qualquer um dos dois, `make prog` devolve o computador à placa.

O projeto usa 70% da lógica, e os tempos continuam com folga. Nada foi commitado ainda: são os arquivos novos em `tang9k/`, a BIOS, os dois chips que ganharam pinos (`PIT8253` e `UART8250`), os testes e o README.

