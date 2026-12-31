// O monitor, o teclado e a mão que troca os disquetes do 8088-Minix1 (Verilator, DPI-C).
//
// Com o terminal: desenha a tela 80x25 e transforma cada tecla nos códigos do teclado do
// PC (apertar e soltar). Ctrl+] sai. F5 a F8 põe o disquete 1 a 4 na unidade 0;
// Alt+1 a Alt+4 também, se o terminal não usar essas teclas para mudar de aba.
//
// Com um roteiro: imprime o texto da tela linha a linha, como uma impressora, e segue o
// arquivo. Um comando por linha; '#' é comentário:
//   espera TEXTO     até TEXTO aparecer (só conta o que veio depois da última espera)
//   digita TEXTO     digita e aperta Enter          tecla TEXTO    digita sem Enter
//   ctrl D           Ctrl e a letra
//   disquete A 2     põe o disquete 2 (de 0 a 3) na unidade A (0) ou B (1)
//   pausa N          N milhares de clocks
//   prazo N          desiste se uma espera passar de N milhões de clocks (padrão: 60)
//   fim              encerra com sucesso (o fim do arquivo também)
//   inclui ARQUIVO   segue os comandos de outro roteiro da mesma pasta
#include <csignal>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <fstream>
#include <poll.h>
#include <string>
#include <termios.h>
#include <unistd.h>
#include <vector>
#include "Vtb.h"
#include "verilated.h"

static unsigned char vram[16384];
static bool mudou = true, interativo = false;
static int unidade[2] = {0, 3};
static std::deque<int> teclas;                  // códigos à espera da CPU

// ---------------------------------------------------------------- teclado
static const char *NORMAL = "\0\0331234567890-=\010\tqwertyuiop[]\r\0asdfghjkl;'`\0\\zxcvbnm,./\0*\0 ";
static const char *SHIFT  = "\0\033!@#$%^&*()_+\010\tQWERTYUIOP{}\r\0ASDFGHJKL:\"~\0|ZXCVBNM<>?\0*\0 ";
enum { N_TECLAS = 58, T_CTRL = 0x1D, T_SHIFT = 0x2A };

static void aperta(int cod, int junto) {
    if (junto) teclas.push_back(junto);
    teclas.push_back(cod);
    teclas.push_back(cod | 0x80);
    if (junto) teclas.push_back(junto | 0x80);
}

static void digita(unsigned char c) {
    if (c == '\n') c = '\r';
    if (c == 0x7F) c = 8;                       // Backspace do terminal
    for (int i = 1; i < N_TECLAS; i++) if ((unsigned char)NORMAL[i] == c) { aperta(i, 0); return; }
    for (int i = 1; i < N_TECLAS; i++) if ((unsigned char)SHIFT[i] == c) { aperta(i, T_SHIFT); return; }
    if (c < 32) for (int i = 1; i < N_TECLAS; i++) if (NORMAL[i] == c + 0x60) { aperta(i, T_CTRL); return; }
    if (c == 0x1C) aperta(0x2B, T_CTRL);        // Ctrl+contrabarra
}

// ---------------------------------------------------------------- o texto, na ordem
static std::string novo;                        // desde a última espera
static std::string linha(80, ' ');
static int linhaAtual = -1, ultimo = -2;
static std::string mostrado;                    // o que já saiu da linha atual
static bool escreveu = false;

static void mostra() {                          // o que falta da linha, sem terminar a linha
    std::string t = linha.substr(0, linha.find_last_not_of(' ') + 1);
    if (t.compare(0, mostrado.size(), mostrado) != 0) {      // mudou o que já saiu: escreve por cima
        printf("\r%*s\r", (int)mostrado.size(), "");
        mostrado.clear();
    }
    printf("%s", t.c_str() + mostrado.size());
    fflush(stdout);
    mostrado = t;
}

static void imprime() {
    mostra();
    if (!mostrado.empty()) printf("\n");
    fflush(stdout);
    mostrado.clear();
    linha.assign(80, ' ');
}

extern "C" void con_grava(int ender, int dado) {
    unsigned char antes = vram[ender];
    vram[ender] = dado;
    if (antes != dado) mudou = true;
    if (interativo || (ender & 1) || dado == 0) return;
    int lin = ender / 160, col = ender % 160 / 2;
    if (lin != linhaAtual) {
        if (linhaAtual >= 0) { imprime(); novo += '\n'; }
        linhaAtual = lin;
        ultimo = -2;
    }
    if (col == 0 && ultimo >= 0 && ultimo != ender - 2) { imprime(); }
    linha[col] = dado;
    escreveu = true;
    if (dado != ' ' || ender == ultimo + 2) novo += (char)dado;
    ultimo = ender;
}

// ---------------------------------------------------------------- terminal
static struct termios original;
static bool cru = false;
static void restaura() {
    if (!cru) return;
    cru = false;
    tcsetattr(0, TCSANOW, &original);
    printf("\033[0m\033[?25h\033[28;1H\n");
    fflush(stdout);
}
static void sinal(int s) { restaura(); std::signal(s, SIG_DFL); std::raise(s); }

static void desenha(int cursor, int inicio, long long n) {
    std::string s = "\033[?25l";
    for (int l = 0; l < 25; l++) {
        s += "\033[" + std::to_string(l + 1) + ";1H";
        for (int c = 0; c < 80; c++) {
            unsigned char k = vram[2 * (inicio + l * 80 + c) & 0x3FFF];
            s += k >= 32 && k < 127 ? (char)k : ' ';
        }
    }
    char b[200];
    snprintf(b, sizeof b, "\033[26;1H\033[7m A: disquete %d   B: disquete %d   F5..F8 troca o de A   "
             "Ctrl+] sai   %6lld M clocks \033[0m", unidade[0] + 1, unidade[1] + 1, n / 1000000);
    s += b;
    int p = (cursor - inicio) & 0x1FFF;
    if (p < 2000) s += "\033[" + std::to_string(p / 80 + 1) + ";" + std::to_string(p % 80 + 1) + "H\033[?25h";
    if (write(1, s.data(), s.size()) < 0) {}
}

static int le_terminal() {
    struct pollfd p = {0, POLLIN, 0};
    if (poll(&p, 1, 0) <= 0) return -1;
    unsigned char b[64];
    int k = read(0, b, sizeof b);
    if (k <= 0) return -2;
    for (int i = 0; i < k; i++) {
        if (b[i] == 0x1D) return -2;            // Ctrl+]
        if (b[i] == 27 && i + 1 < k) {
            if (b[i + 1] >= '1' && b[i + 1] <= '4') { unidade[0] = b[++i] - '1'; mudou = true; continue; }
            if (b[i + 1] == 'O' && i + 2 < k && b[i + 2] >= 'P' && b[i + 2] <= 'S') {
                aperta(0x3B + b[i + 2] - 'P', 0); i += 2; continue;      // F1 a F4
            }
            if (i + 4 < k && b[i + 1] == '[' && b[i + 2] == '1' && b[i + 4] == '~') {
                static const char F5a8[] = "5789";            // ESC [15~ [17~ [18~ [19~
                if (const char *q = strchr(F5a8, b[i + 3])) { unidade[0] = q - F5a8; mudou = true; }
                i += 4; continue;
            }
            if (b[i + 1] == '[' && i + 2 < k) {
                const char *S = "ABCD"; static const int COD[] = {0x48, 0x50, 0x4D, 0x4B};
                if (const char *q = strchr(S, b[i + 2])) aperta(COD[q - S], 0);
                i += 2; continue;
            }
        }
        digita(b[i]);
    }
    return 0;
}

// ---------------------------------------------------------------- roteiro
static std::vector<std::string> passos;
static size_t passo = 0;
static long long desde = -1, prazo = 60000000;

static int termina(long long n) {
    imprime();
    printf("(roteiro completo em %.1f milhões de clocks)\n", n / 1e6);
    fflush(stdout);
    return -2;
}

static int segue_roteiro(long long n) {
    while (passo < passos.size()) {
        std::string &l = passos[passo];
        size_t e = l.find(' ');
        std::string cmd = l.substr(0, e), arg = e == std::string::npos ? "" : l.substr(e + 1);
        if (desde < 0) desde = n;
        if (cmd == "espera") {
            size_t p = novo.find(arg);
            if (p == std::string::npos) {
                if (n - desde < prazo) return -1;
                imprime();
                printf("\n*** esperava \"%s\" e não veio em %lld milhões de clocks\n", arg.c_str(), prazo / 1000000);
                return -3;
            }
            novo.erase(0, p + arg.size());
        } else if (cmd == "digita" || cmd == "tecla") {
            for (char c : arg) digita(c);
            if (cmd == "digita") digita('\r');
        } else if (cmd == "ctrl") {
            digita(arg[0] & 0x1F);
        } else if (cmd == "disquete") {
            unidade[arg[0] == 'B'] = arg[2] - '0';
        } else if (cmd == "pausa") {
            if (n - desde < atoll(arg.c_str()) * 1000) return -1;
        } else if (cmd == "prazo") {
            prazo = atoll(arg.c_str()) * 1000000;
        } else if (cmd == "fim") {
            return termina(n);
        } else {
            printf("*** não entendi: %s\n", l.c_str());
            return -3;
        }
        passo++;
        desde = -1;
        if (!teclas.empty()) return -1;
    }
    return termina(n);
}

static bool carrega(const std::string &nome) {
    std::ifstream f(nome);
    if (!f) { printf("não consegui abrir %s\n", nome.c_str()); return false; }
    for (std::string l; std::getline(f, l);) {
        if (l.empty() || l[0] == '#') continue;
        if (l.rfind("inclui ", 0) == 0) {
            if (!carrega(nome.substr(0, nome.rfind('/') + 1) + l.substr(7))) return false;
        } else passos.push_back(l);
    }
    return true;
}

// ---------------------------------------------------------------- chamadas do Verilog
extern "C" int con_inicia(const char *roteiro) {
    if (*roteiro) {
        return !carrega(roteiro);
    }
    if (!isatty(0)) { printf("sem roteiro, preciso de um terminal\n"); return 1; }
    interativo = true;
    tcgetattr(0, &original);
    struct termios t = original;
    t.c_iflag &= ~(ICRNL | INLCR | IXON);
    t.c_lflag &= ~(ICANON | ECHO | ISIG);
    t.c_cc[VMIN] = 0;
    t.c_cc[VTIME] = 0;
    tcsetattr(0, TCSANOW, &t);
    cru = true;
    std::atexit(restaura);
    std::signal(SIGTERM, sinal);
    std::signal(SIGHUP, sinal);
    printf("\033[2J");
    return 0;
}

// n < 0: o teclado ainda está ocupado com a tecla anterior (o clock é -n - 1)
extern "C" int con_passo(int cursor, int inicio, long long n) {
    bool ocupado = n < 0;
    if (ocupado) n = -n - 1;
    if (interativo) {
        static int cAntes = -1, iAntes = -1;
        if (n % 20000 == 0 && le_terminal() == -2) return -2;
        if (n % 40000 == 0 && (mudou || cursor != cAntes || inicio != iAntes || n % 4000000 == 0)) {
            desenha(cursor, inicio, n);
            mudou = false; cAntes = cursor; iAntes = inicio;
        }
    } else {
        static long long quieto = 0;            // meio milhão de clocks sem escrever: mostra a linha
        if (escreveu) { escreveu = false; quieto = n + 500000; }
        else if (quieto && n >= quieto) { quieto = 0; mostra(); }
        if (teclas.empty()) {
            int r = segue_roteiro(n);
            if (r != -1) return r;
        }
    }
    if (ocupado || teclas.empty()) return -1;
    int c = teclas.front();
    teclas.pop_front();
    return c;
}

extern "C" int con_disco() { return unidade[0] | unidade[1] << 2; }

int main(int argc, char **argv) {
    VerilatedContext ctx;
    ctx.commandArgs(argc, argv);
    Vtb topo{&ctx};
    while (!ctx.gotFinish()) {
        topo.clk = 0; topo.eval();
        topo.clk = 1; topo.eval();
        ctx.timeInc(1);
    }
    topo.final();
    return 0;
}
