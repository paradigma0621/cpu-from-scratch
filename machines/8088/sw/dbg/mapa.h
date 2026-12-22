/* Gerador do .MAP: liga-se aos ganchos do núcleo do ASM (sw/dos/asm/asm.h) e
 * escreve, na última passada, cada símbolo e o endereço de cada linha do fonte.
 * Não depende de plataforma: o texto sai pela função escreve. */
#ifndef MAPA_H
#define MAPA_H

/* Instala os ganchos e escreve o cabeçalho. fonte é só para o cabeçalho.
 * Chamar antes de asm_monta. */
void mapa_liga(void (*escreve)(const char *s), const char *fonte);

#endif
