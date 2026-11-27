/* =============================================================================
 *  Gerador do .MAP do ASM (para o debugger).
 *
 *  Um arquivo de texto, uma informação por linha, na ordem do fonte:
 *
 *    ; mapa gerado pelo ASM a partir de HELLO.ASM
 *    E 0080 psp_tam        constante (equ): nome e valor
 *    S 0100 inicio         rótulo: endereço no segmento do .COM
 *    L 0100 18             a linha 18 do fonte começa no endereço 0100h
 *
 *  Os valores são hexadecimais de 4 dígitos; o número da linha é decimal.
 *  Só as linhas que geram bytes (instruções e dados) aparecem como L. Os
 *  nomes estão em minúsculas, como o ASM os guarda; os locais (.x) aparecem
 *  com o nome completo (inicio.x).
 * ============================================================================= */
#include "../dos/asm/asm.h"
#include "mapa.h"

static void (*escreve)(const char *s);

static char *hex4(char *b, unsigned v)
{
    int i;
    for (i = 3; i >= 0; i--) {
        unsigned d = v & 15;
        b[i] = (char)(d < 10 ? '0' + d : 'A' + d - 10);
        v >>= 4;
    }
    return b + 4;
}

static char *decimal(char *b, unsigned v)
{
    char t[6];
    int n = 0;
    do { t[n++] = (char)('0' + v % 10); v /= 10; } while (v);
    while (n) *b++ = t[--n];
    return b;
}

static void ao_simbolo(const char *nome, unsigned valor, int constante)
{
    char b[48], *q = b;
    *q++ = constante ? 'E' : 'S';
    *q++ = ' ';
    q = hex4(q, valor);
    *q++ = ' ';
    while (*nome && q < b + 44) *q++ = *nome++;
    *q++ = '\r';
    *q++ = '\n';
    *q = 0;
    escreve(b);
}

static void ao_linha(unsigned linha, unsigned endereco)
{
    char b[20], *q = b;
    *q++ = 'L';
    *q++ = ' ';
    q = hex4(q, endereco);
    *q++ = ' ';
    q = decimal(q, linha);
    *q++ = '\r';
    *q++ = '\n';
    *q = 0;
    escreve(b);
}

void mapa_liga(void (*e)(const char *s), const char *fonte)
{
    escreve = e;
    asm_ao_simbolo = ao_simbolo;
    asm_ao_linha = ao_linha;
    escreve("; mapa gerado pelo ASM a partir de ");
    escreve(fonte);
    escreve("\r\n; E valor constante | S endereco rotulo | L endereco linha-do-fonte\r\n");
}
