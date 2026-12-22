# O arquivo bios.S que vc criou serve de base suficiente de criação de interrupções de bios tanto para executar no DOS 2.0 como no 6.22?

Para o DOS 2.0 serve: foi testado no QEMU e na simulação do seu HDL. Para o 6.22, provavelmente serve para dar boot e usar o prompt, mas não testei, e há algumas lacunas.

## O que já atende o DOS 6.22
- **Boot (INT 19h)** e **disquete (INT 13h)**: o setor de boot do 6.22 só usa CHS e a tabela da INT 1Eh, e as duas coisas existem. Como a geometria vem do BPB, uma imagem de **1,44 MB** (18 setores, 2 cabeças, 2880 setores) funciona; o `Disk.v` aceita até 2 MB.
- **AH=08h (parâmetros do drive)**: o DOS 3.2+ usa essa função para saber o tipo de drive, e ela devolve o tipo 4 (1,44 MB).
- **Buffer além de 64 KB**: não existe o erro 09h (fronteira de DMA), porque a BIOS normaliza ES:BX e o IDE não usa DMA.
- **Sem disco rígido**: as consultas com DL=80h respondem "não há", e o DOS segue sem C:.
- **Detecções do 5.0/6.x**: o DOS faz INT 10h AH=12h/1Ah (EGA/VGA), INT 15h AH=C0h e INT 1Ah AH=02h-05h (RTC do AT). A BIOS deixa os registros como estavam ou responde CF=1, que é exatamente a resposta de um PC/XT, então o DOS conclui que não há EGA, VGA nem RTC.
- **Teclado estendido**: a INT 16h já tem AH=10h/11h/12h.
- **Pilhas do DOS (`STACKS=`)**: o DOS intercepta as IRQs e chama os vetores originais; os da BIOS existem.
- **Espera de F5/F8**: o "Starting MS-DOS..." espera ~2 s em ticks, cerca de 2,4 milhões de clocks na simulação. Demora, mas funciona.

## O que falta ou fica limitado
1. **INT 13h AH=15h/16h (troca de disquete)**: hoje respondem "função inválida". O DOS então supõe que o disquete pode ter sido trocado e relê o FAT com frequência. Funciona, mas fica bem mais lento na simulação. O certo é AH=15h devolver "disquete sem linha de troca" (AH=01 com CF=0).
2. **INT 13h AH=17h/18h (tipo de mídia)**: o `FORMAT` do 6.22 chama essas funções. Sem elas, ele pode recusar formatar 1,44 MB. Formatar uma imagem quase não faz sentido, mas é bom ter os stubs.
3. **Programas de tela cheia não funcionam**: `EDIT`, `DOSSHELL`, `MSD`, `DEFRAG`, `MSBACKUP`, `SCANDISK` e o próprio `SETUP` da instalação escrevem direto na memória de vídeo (B000h/B800h), e o vídeo da BIOS vai só pela serial. O `COMMAND.COM` e os programas de linha (`DIR`, `COPY`, `EDLIN`, `DEBUG`, `CHKDSK`) funcionam. Por isso use uma **imagem de disquete de boot já pronta**, sem instalar pelo `SETUP`.
4. **Velocidade**: o 6.22 carrega uns 130 KB (`IO.SYS` ~40 KB, `MSDOS.SYS` ~38 KB, `COMMAND.COM` ~54 KB), contra uns 40 KB do 2.0. Na minha estimativa, sem medir, o boot leva várias vezes os ~3,6 milhões de clocks do 2.0.
5. **Data errada no boot**: a causa ainda está em aberto (o contador de dias vira `FFFF` só na simulação). Ela pode aparecer também no 6.22, se for a mesma instrução.

Para confirmar, o mais barato é dar boot primeiro no QEMU com uma imagem de boot do 6.22:

```sh
qemu-system-i386 -M isapc -bios sw/bios.bin -nographic \
    -drive file=misc/dos622.img,format=raw,if=ide
```

