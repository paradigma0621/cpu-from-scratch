# O que o MINIX 1.1 pede do hardware

O MINIX 1 foi escrito para um PC específico: ele conversa direto com os chips, sem passar
pela BIOS depois do boot. Esta é a comparação, porta por porta, entre o que o núcleo dele
acessa e o que a máquina [`../8088`](../../8088) já tinha. Ela saiu da leitura das fontes do
MINIX 1.1 (`kernel/floppy.c`, `tty.c`, `clock.c`, `printer.c`, `wini.c`, `klib88`).

| O que o MINIX usa | Portas / interrupção | O 8088 tinha? | O que foi feito |
|---|---|---|---|
| Interrupções (8259) | 20h, 21h; também escreve em A1h, que um PC ignora | sim | reaproveitado |
| Relógio (8253), canal 0 a 60 Hz | 40h, 43h; IRQ0 | sim | reaproveitado |
| Bipe, canal 2 | 42h, 43h, 61h | não | as escritas são aceitas; não há som |
| Teclado | 60h; IRQ1 | só na versão da placa | `PortasPC` |
| Teclado: "já li" | 61h, bit 7 | não | `PortasPC` ganhou a porta 61h |
| Vídeo CGA | B8000h, 3D4h, 3D5h, 3DAh | só na versão da placa | `PortasPC` |
| Disquete (NEC 765) | 3F2h, 3F4h, 3F5h; IRQ6 | não (tinha IDE) | chip novo, `FDC765` |
| DMA (8237), canal 2 | 04h, 05h, 0Ah, 0Bh, 0Ch, 81h | não | chip novo, `DMA8237` |
| Disco rígido (XT) | 320h–323h; IRQ5 | não | a BIOS diz que há zero discos |
| Impressora | 378h–37Ah; IRQ7 | não | não existe; só o `lpr` sente falta |

## O que o MINIX pede da BIOS

Só até o `=` do menu de boot, e no verificador de disquetes que aparece ali:

| Serviço | Uso |
|---|---|
| INT 10h, AH = 0, 2, 0Eh | texto do menu |
| INT 11h | bits 5–4 diferentes de 11: vídeo em cores |
| INT 13h, AH = 0, 2, 3 | carregar o sistema; conferir e criar sistemas de arquivos |
| INT 16h, AH = 0 | a tecla do menu |
| 0000:0475h | quantos discos rígidos há (0) |
| byte FFFFEh | FCh seria um PC-AT, com outro disquete e outro 8259; aqui é FFh, "IBM PC" |

## Por que trocar a máquina, e não o MINIX

A máquina `../8088` tem disco IDE, que só apareceu depois do MINIX 1. Havia dois caminhos:
escrever um driver de IDE para o MINIX, ou dar a ele o disquete que espera. Aqui vale o
segundo: os disquetes são os de 1987, **sem um byte mudado**.

## Detalhes que só apareceram com o MINIX de verdade

- **A interrupção não pode chegar cedo demais.** O driver manda o comando e só depois vai
  dormir à espera da IRQ6. Se ela chega antes, o núcleo guarda o aviso e só o entrega na
  interrupção seguinte, a do relógio: funciona, mas cada passo custa um tique (16 ms).
  O `FDC765` espera 4096 clocks, como se o braço estivesse andando.
- **O resultado aponta para o setor seguinte.** O MINIX subtrai a posição pedida da
  devolvida para saber quantos setores passaram, e recusa se a conta não bater.
- **O setor 15 precisa falhar.** O boot tenta lê-lo para descobrir se o disquete é de
  1,2 MB. Num de 360 KB a controladora responde "não achei".
- **O setor de boot não tem a assinatura 55 AA.** A BIOS do primeiro PC não a conferia.
- **O teclado tem um limite de velocidade.** Com teclas a cada 6 mil clocks, o MINIX perdia
  letras; por isso o simulador dá 40 mil clocks entre uma e outra.
- **`LOCK NOP`.** O núcleo tem essa sequência. No 8088 ela é inofensiva; do 386 em diante é
  instrução inválida.
