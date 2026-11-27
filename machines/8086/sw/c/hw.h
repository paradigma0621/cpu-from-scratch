/* Acesso ao hardware do Computador 8086 a partir de C (gcc-ia16). */
#ifndef HW_H
#define HW_H

/* portas de E/S (ver docs/arquitetura.md) */
#define COM1      0x3F8     /* UART8250: dado */
#define COM1_IER  0x3F9     /* habilita interrupções */
#define COM1_LSR  0x3FD     /* estado da linha: bit 0 = dado recebido, bit 5 = THRE */
#define PIC_CMD   0x20      /* PIC8259: EOI */
#define PIC_MASK  0x21      /* PIC8259: máscara */
#define PIT0      0x40      /* PIT8253: canal 0 */

static inline unsigned char inb(unsigned short port)
{
    unsigned char v;
    __asm__ volatile ("inb %%dx, %%al" : "=a" (v) : "d" (port));
    return v;
}

static inline void outb(unsigned short port, unsigned char v)
{
    __asm__ volatile ("outb %%al, %%dx" : : "a" (v), "d" (port));
}

#endif
