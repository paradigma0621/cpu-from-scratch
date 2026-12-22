// Simula a placa do pino da UART até os símbolos TMDS, com Verilator.
//
// Para cada tecla: envia os bytes pela UART, espera o programa desenhar,
// decodifica um quadro HDMI (como um monitor faria), confere os tempos de
// 640x480 e grava a imagem em PPM.
//
// Uso: sim_hdmi +rom=prog.hack <pasta> [nome=bytes em hexa]...
//      ex.: sim_hdmi +rom=p.hack out inicio= A=41 cima=1b5b41
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <memory>
#include <string>
#include <vector>
#include <verilated.h>
#include "Vhack_hdmi.h"

static const int CLKS_BIT = 219, HT = 800, VT = 525, QUADRO = HT * VT;
static std::unique_ptr<Vhack_hdmi> dut;

struct Simbolo { bool de; int valor; };          // valor: cor, ou {vs,hs} se !de

static Simbolo decodifica(int q) {
    switch (q) {
        case 0b1101010100: return {false, 0};
        case 0b0010101011: return {false, 1};
        case 0b0101010100: return {false, 2};
        case 0b1010101011: return {false, 3};
    }
    int d = q & 0xFF, r;
    if (q & 0x200) d ^= 0xFF;
    r = d & 1;
    for (int i = 1; i < 8; i++) {
        int b = ((d >> i) ^ (d >> (i - 1))) & 1;
        if (!(q & 0x100)) b ^= 1;
        r |= b << i;
    }
    return {true, r};
}

static int saldo[3], pior = 0;                    // equilíbrio de cada canal (uns - zeros)
static void clk() {
    dut->clk = 0; dut->eval();
    dut->clk = 1; dut->eval();
    const int q[3] = {dut->tmds_b, dut->tmds_g, dut->tmds_r};
    for (int c = 0; c < 3; c++) {
        if (!decodifica(q[c]).de) { saldo[c] = 0; continue; }
        saldo[c] += 2 * __builtin_popcount(q[c]) - 10;
        if (abs(saldo[c]) > pior) pior = abs(saldo[c]);
    }
}

static void uart(int byte) {
    int bits = (byte << 1) | 0x200;               // start, dados, stop
    for (int i = 0; i < 10; i++) {
        dut->uart_rx = (bits >> i) & 1;
        for (int k = 0; k < CLKS_BIT; k++) clk();
    }
}

static bool vsync() {                             // ativo em 0
    Simbolo s = decodifica(dut->tmds_b);
    return !s.de && !(s.valor & 2);
}

static bool captura(const std::string &arq) {
    int n = 0;
    while (vsync()) clk();
    while (!vsync()) if (clk(), ++n > 2 * QUADRO) { puts("FALHA: sem vsync"); return false; }
    // Agora no 1º clock da linha 490, coluna 0: o vsync muda junto com a coluna 0.
    std::vector<uint8_t> img(640 * 480 * 3);
    int erros = 0;
    for (int i = 0; i < QUADRO; i++, clk()) {
        int x = i % HT, y = (490 + i / HT) % VT;
        Simbolo b = decodifica(dut->tmds_b), g = decodifica(dut->tmds_g), r = decodifica(dut->tmds_r);
        bool de = x < 640 && y < 480;
        int hs = !(x >= 656 && x < 752), vs = !(y >= 490 && y < 492);
        if (b.de != de || g.de != de || r.de != de || (!de && b.valor != (vs << 1 | hs))) { erros++; continue; }
        if (de) {
            uint8_t *p = &img[(y * 640 + x) * 3];
            p[0] = r.valor; p[1] = g.valor; p[2] = b.valor;
        }
    }
    if (erros) { printf("FALHA: %d clocks fora do padrão 640x480 em %s\n", erros, arq.c_str()); return false; }
    FILE *f = fopen(arq.c_str(), "wb");
    if (!f) { perror(arq.c_str()); return false; }
    fprintf(f, "P6\n640 480\n255\n");
    fwrite(img.data(), 1, img.size(), f);
    fclose(f);
    return true;
}

int main(int argc, char **argv) {
    Verilated::commandArgs(argc, argv);
    std::vector<std::string> args;
    for (int i = 1; i < argc; i++) if (argv[i][0] != '+') args.push_back(argv[i]);
    if (args.empty()) { puts("uso: sim_hdmi +rom=prog.hack <pasta> [nome=hexa]..."); return 2; }
    dut = std::make_unique<Vhack_hdmi>();
    dut->uart_rx = 1; dut->reset = 1;
    for (int i = 0; i < 16; i++) clk();
    dut->reset = 0;

    bool ok = true;
    for (size_t a = 1; a < args.size(); a++) {
        size_t eq = args[a].find('=');
        std::string nome = args[a].substr(0, eq), hexa = args[a].substr(eq + 1);
        for (size_t i = 0; i + 1 < hexa.size(); i += 2) uart(std::stoi(hexa.substr(i, 2), nullptr, 16));
        for (int i = 0; i < 9 * QUADRO; i++) clk();   // 150 ms: desenha e solta a tecla
        ok &= captura(args[0] + "/" + nome + ".ppm");
    }
    printf("saldo TMDS máximo: %d\n", pior);
    if (pior > 10) { puts("FALHA: canal TMDS desequilibrado"); ok = false; }
    dut->final();
    dut.reset();                                  // antes do contexto global do Verilator
    return ok ? 0 : 1;
}
