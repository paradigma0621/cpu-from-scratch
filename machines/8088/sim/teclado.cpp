// Teclado do terminal para o banco de testes do Computer8086 (Verilator, DPI-C).
//
// teclado_inicia() põe o terminal em modo cru: cada tecla chega na hora, sem
// eco (quem ecoa é o programa na máquina, pela serial) e sem sinais, para que
// o Ctrl+C chegue ao DOS. O terminal volta ao normal na saída.
// teclado_le() não bloqueia: devolve o próximo byte, -1 se ainda não há tecla,
// -2 se a pessoa pediu para sair (Ctrl+]) e -3 se a entrada acabou (pipe).
#include <csignal>
#include <cstdlib>
#include <poll.h>
#include <termios.h>
#include <unistd.h>

static struct termios original;
static bool cru = false;

static void restaura() {
    if (cru) {
        tcsetattr(0, TCSANOW, &original);
        cru = false;
    }
}

static void sinal(int s) {
    restaura();
    std::signal(s, SIG_DFL);
    std::raise(s);
}

extern "C" int teclado_inicia() {
    if (!isatty(0))
        return 0;                      // pipe ou arquivo: lê como vier
    tcgetattr(0, &original);
    struct termios t = original;
    t.c_iflag &= ~(ICRNL | INLCR | IXON);  // Enter = CR (13); Ctrl+S/Q vão para a máquina
    t.c_lflag &= ~(ICANON | ECHO | ISIG);  // tecla a tecla, sem eco, sem Ctrl+C local
    t.c_cc[VMIN] = 0;
    t.c_cc[VTIME] = 0;
    tcsetattr(0, TCSANOW, &t);
    cru = true;
    std::atexit(restaura);
    std::signal(SIGTERM, sinal);
    std::signal(SIGHUP, sinal);
    return 1;
}

extern "C" int teclado_le() {
    struct pollfd p = {0, POLLIN, 0};
    if (poll(&p, 1, 0) <= 0)
        return -1;
    unsigned char c;
    if (read(0, &c, 1) != 1)
        return -3;
    if (c == 0x1D)                     // Ctrl+]
        return -2;
    return c;
}
