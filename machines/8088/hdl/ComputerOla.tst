// Teste do computador inteiro no simulador oficial.
// Programa (sw/ola.S): AX = 6 x 7 com MUL e envia AL pela serial (COM1).
// Ao fim, txData deve ser 2Ah (42, o caractere '*').
// A ROM (sw/ola.bin) é escrita pelos "set ROM32K[i]" abaixo; para regerar:
//   python3 tools/monta.py sw/ola.S && python3 tools/rom_tst.py sw/ola.bin hdl/ComputerOla.tst
load Computer8086.hdl,
output-file ComputerOla.out,
compare-to ComputerOla.cmp,
output-list txData%X1.2.1;

// ROM: inicio (tools/rom_tst.py sw/ola.bin)
set ROM32K[0] %X06B0,
set ROM32K[1] %X07B3,
set ROM32K[2] %XE3F6,
set ROM32K[3] %XF8BA,
set ROM32K[4] %XEE03,
set ROM32K[5] %X00F4,
set ROM32K[32760] %X00EA,
set ROM32K[32762] %X00F0,
// ROM: fim
set reset 1, set rxStrobe 0, set rxData 0,
tick, tock, tick, tock,
set reset 0,
repeat 160 {
    tick, tock;
}
output;
