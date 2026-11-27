// Simulação interativa do hack_computer com Verilator + SDL2.
//
// A janela mostra a memória de vídeo lida pela porta de vídeo (vaddr/vdata),
// do mesmo jeito que o controlador HDMI/LCD vai ler no FPGA. O teclado do PC
// alimenta a entrada kbd com os códigos do Hack.
//
// Argumentos:
//   +rom=<arquivo.hack>   programa (obrigatório; o Makefile passa via HACK=)
//   +scale=<n>            ampliação da janela (padrão 2)
//   +hz=<n>               limita a velocidade a n instruções Hack/s
//                         (ex.: +hz=13500000 = clock de 27 MHz / 2 do Tang 9K)
// Teclas especiais do simulador: Ctrl+R = reset.  Fechar a janela = sair.

#include <SDL2/SDL.h>
#include <verilated.h>
#include "Vhack.h"

#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <memory>

static const int W = 512, H = 256, WORDS = 8192;

// Converte uma tecla do SDL para o código do teclado Hack (0 = sem mapeamento).
static uint16_t hack_key(const SDL_Keysym &k) {
    const bool shift = (k.mod & KMOD_SHIFT) != 0;
    switch (k.sym) {
        case SDLK_RETURN: case SDLK_KP_ENTER: return 128;
        case SDLK_BACKSPACE: return 129;
        case SDLK_LEFT:      return 130;
        case SDLK_UP:        return 131;
        case SDLK_RIGHT:     return 132;
        case SDLK_DOWN:      return 133;
        case SDLK_HOME:      return 134;
        case SDLK_END:       return 135;
        case SDLK_PAGEUP:    return 136;
        case SDLK_PAGEDOWN:  return 137;
        case SDLK_INSERT:    return 138;
        case SDLK_DELETE:    return 139;
        case SDLK_ESCAPE:    return 140;
        default: break;
    }
    if (k.sym >= SDLK_F1 && k.sym <= SDLK_F12) return 141 + (k.sym - SDLK_F1);
    if (k.sym >= 'a' && k.sym <= 'z') return shift ? k.sym - 32 : k.sym;
    if (k.sym >= 32 && k.sym < 127) {
        if (!shift) return k.sym;
        static const char base[]  = "1234567890-=[]\\;',./`";
        static const char upper[] = "!@#$%^&*()_+{}|:\"<>?~";
        const char *p = strchr(base, (char)k.sym);
        return p ? upper[p - base] : k.sym;
    }
    return 0;
}

static long plusarg_int(int argc, char **argv, const char *name, long def) {
    const size_t n = strlen(name);
    for (int i = 1; i < argc; i++)
        if (argv[i][0] == '+' && !strncmp(argv[i] + 1, name, n) && argv[i][1 + n] == '=')
            return strtol(argv[i] + 2 + n, nullptr, 10);
    return def;
}

int main(int argc, char **argv) {
    auto ctx = std::make_unique<VerilatedContext>();
    ctx->commandArgs(argc, argv);
    auto top = std::make_unique<Vhack>(ctx.get());

    const int  scale = (int)plusarg_int(argc, argv, "scale", 2);
    const long hz    = plusarg_int(argc, argv, "hz", 0);

    if (SDL_Init(SDL_INIT_VIDEO) != 0) {
        fprintf(stderr, "SDL_Init: %s\n", SDL_GetError());
        return 1;
    }
    SDL_Window *win = SDL_CreateWindow("Hack (Tang 9K, config B)", SDL_WINDOWPOS_CENTERED,
                                       SDL_WINDOWPOS_CENTERED, W * scale, H * scale, 0);
    SDL_Renderer *ren = SDL_CreateRenderer(win, -1, SDL_RENDERER_ACCELERATED | SDL_RENDERER_PRESENTVSYNC);
    SDL_Texture *tex = SDL_CreateTexture(ren, SDL_PIXELFORMAT_ARGB8888, SDL_TEXTUREACCESS_STREAMING, W, H);

    static uint16_t vram[WORDS];
    static uint32_t pixels[W * H];

    // Um clock do FPGA (clk e vclk juntos). A cada borda a porta de vídeo
    // varre uma palavra, como um controlador de vídeo faria.
    uint32_t vaddr = 0;
    uint64_t clocks = 0;
    auto clock = [&]() {
        top->vaddr = vaddr;
        top->clk = 1; top->vclk = 1; top->eval();
        vram[vaddr] = top->vdata;          // leitura síncrona: dado de vaddr
        vaddr = (vaddr + 1) & (WORDS - 1);
        top->clk = 0; top->vclk = 0; top->eval();
        clocks++;
    };

    top->kbd = 0;
    top->reset = 1;
    for (int i = 0; i < 4; i++) clock();
    top->reset = 0;

    bool running = true;
    int reset_clocks = 0;
    uint32_t t_frame = SDL_GetTicks(), t_title = t_frame, t_start = t_frame;
    uint64_t clocks_title = clocks;
    SDL_Keycode held = 0;

    while (running) {
        // Executa uma fatia de simulação.
        const int slice = 20000;
        for (int i = 0; i < slice; i++) clock();
        if (reset_clocks > 0 && (reset_clocks -= slice) <= 0) top->reset = 0;

        // Limitador opcional de velocidade (instruções = clocks / 2).
        if (hz > 0) {
            uint64_t target_ms = (clocks / 2) * 1000 / (uint64_t)hz;
            uint32_t now = SDL_GetTicks() - t_start;
            if (target_ms > now) SDL_Delay((uint32_t)(target_ms - now));
        }

        uint32_t now = SDL_GetTicks();
        if (now - t_frame < 16) continue;
        t_frame = now;

        SDL_Event e;
        while (SDL_PollEvent(&e)) {
            if (e.type == SDL_QUIT) running = false;
            else if (e.type == SDL_KEYDOWN && !e.key.repeat) {
                if (e.key.keysym.sym == SDLK_r && (e.key.keysym.mod & KMOD_CTRL)) {
                    top->reset = 1;
                    reset_clocks = 4;
                    continue;
                }
                uint16_t code = hack_key(e.key.keysym);
                if (code) { top->kbd = code; held = e.key.keysym.sym; }
            } else if (e.type == SDL_KEYUP && e.key.keysym.sym == held) {
                top->kbd = 0;
                held = 0;
            }
        }

        for (int w = 0; w < WORDS; w++) {
            const uint16_t v = vram[w];
            uint32_t *p = &pixels[w * 16];   // 32 palavras por linha, 16 pixels cada
            for (int b = 0; b < 16; b++) p[b] = (v >> b) & 1 ? 0xFF000000u : 0xFFFFFFFFu;
        }
        SDL_UpdateTexture(tex, nullptr, pixels, W * sizeof(uint32_t));
        SDL_RenderClear(ren);
        SDL_RenderCopy(ren, tex, nullptr, nullptr);
        SDL_RenderPresent(ren);

        if (now - t_title >= 1000) {
            double mips = (double)(clocks - clocks_title) / 2.0 / ((now - t_title) / 1000.0) / 1e6;
            char title[128];
            snprintf(title, sizeof title, "Hack (Tang 9K, config B) - %.2f M instr/s", mips);
            SDL_SetWindowTitle(win, title);
            t_title = now;
            clocks_title = clocks;
        }
    }

    top->final();
    SDL_DestroyTexture(tex);
    SDL_DestroyRenderer(ren);
    SDL_DestroyWindow(win);
    SDL_Quit();
    return 0;
}
