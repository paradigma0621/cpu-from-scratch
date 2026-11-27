# =============================================================================
#  HELLO.COM: o esqueleto de um programa para o DOS 2.0 (formato .COM).
#
#  Montar e copiar para a imagem:
#    python3 tools/com.py sw/dos/hello.S --disco misc/dos.img
#  No DOS:   A>hello um dois tres
#
#  Mostra o básico que um programa do DOS usa:
#    - o .COM começa em CS:0100h, com CS = DS = ES = SS = PSP;
#    - a linha de comando fica no PSP: tamanho em 80h, texto a partir de 81h;
#    - INT 21h/09h imprime uma string terminada em '$';
#    - INT 21h/40h grava N bytes num handle (1 = saída padrão), como num arquivo;
#    - INT 21h/4Ch termina e devolve um código (ERRORLEVEL).
# =============================================================================
        .code16
        .arch i8086,nojumps
        .intel_syntax noprefix

        .equ PSP_TAM,  0x80            # tamanho da linha de comando
        .equ PSP_TXT,  0x81            # texto da linha de comando (termina em CR)
        .equ SAIDA,    1               # handle da saída padrão

        .text
inicio:
        mov  dx, offset msg_ola        # 09h: string até o '$'
        mov  ah, 0x09
        int  0x21

        mov  dx, offset msg_args
        mov  ah, 0x09
        int  0x21
        mov  cl, ds:[PSP_TAM]          # 40h: CX bytes de DS:DX no handle BX
        xor  ch, ch
        mov  dx, PSP_TXT
        mov  bx, SAIDA
        mov  ah, 0x40
        int  0x21
        mov  dx, offset msg_fim
        mov  ah, 0x09
        int  0x21

        mov  ax, 0x4C00                # 4Ch: termina com código 0
        int  0x21

msg_ola:  .ascii "Ola! Este HELLO.COM foi montado no Linux e roda no 8086 de HDL.\r\n$"
msg_args: .ascii "Linha de comando: [$"
msg_fim:  .ascii "]\r\n$"
