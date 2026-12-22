/*
 * Olá mundo em C para o Computador 8086 em HDL.
 *   python3 tools/roda.py sw/olamundo.c
 */
#include "c/hw.h"

static void serial_putc(char c)
{
    while (!(inb(COM1_LSR) & 0x20))     /* espera o transmissor ficar livre */
        ;
    outb(COM1, c);
}

static void serial_puts(const char *s)
{
    for (; *s; s++) {
        if (*s == '\n')
            serial_putc('\r');
        serial_putc(*s);
    }
}

static void serial_putdec(unsigned n)
{
    char buf[6];
    int i = 0;
    do {
        buf[i++] = '0' + n % 10;
        n /= 10;
    } while (n);
    while (i)
        serial_putc(buf[--i]);
}

static unsigned contador;               /* na .bss: o crt0 zera */
static unsigned fatorial = 1;           /* na .data: o crt0 copia da ROM */

int main(void)
{
    serial_puts("Olá, mundo! Este texto vem de um programa em C.\n");
    for (contador = 1; contador <= 8; contador++)
        fatorial *= contador;
    serial_puts("8! = ");
    serial_putdec(fatorial);
    serial_puts("\n");
    return 0;
}
