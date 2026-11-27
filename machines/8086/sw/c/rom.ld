/*
 * Script de linker dos programas em C (gcc-ia16, modelo "small").
 *
 * Os endereços são offsets de 16 bits dentro de cada segmento:
 *   .text          CS = F000h, offset 0 = início da ROM (o crt0 vem primeiro)
 *   .rodata/.data  DS = 1000h, offset 0; gravados na ROM logo depois do .text
 *                  (LMA) e copiados para a RAM pelo crt0
 *   .bss           DS, depois do .data; zerado pelo crt0
 * Código e dados usam offsets que se sobrepõem (segmentos diferentes), por isso
 * o monta.py liga com --no-check-sections. O vetor de reset (F000:FFF0) é
 * preenchido pelo monta.py.
 */
OUTPUT_FORMAT("elf32-i386")
OUTPUT_ARCH(i8086)
ENTRY(_start)

MEMORY {
    ROM (rx)  : ORIGIN = 0, LENGTH = 0xFFF0
    RAM (rw)  : ORIGIN = 0, LENGTH = 0xF000   /* o resto do segmento é pilha */
}

SECTIONS {
    .text : {
        KEEP(*(.text.crt0))
        *(.text .text.*)
    } > ROM

    .data : {
        __data_start = .;
        *(.rodata .rodata.*)
        *(.data .data.*)
        . = ALIGN(2);
        __data_end = .;
    } > RAM AT > ROM
    __data_load = LOADADDR(.data);

    .bss (NOLOAD) : {
        __bss_start = .;
        *(.bss .bss.*)
        *(COMMON)
        . = ALIGN(2);
        __bss_end = .;
    } > RAM

    /DISCARD/ : { *(.comment) *(.note*) *(.eh_frame*) }
}
