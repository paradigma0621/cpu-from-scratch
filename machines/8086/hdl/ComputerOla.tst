// Teste do computador inteiro no simulador oficial.
// Programa (sw/ola.S): AX = 6 x 7 com MUL e envia AL pela serial (COM1).
// Ao fim, txData deve ser 2Ah (42, o caractere '*').
load Computer8086.hdl,
output-file ComputerOla.out,
compare-to ComputerOla.cmp,
output-list txData%X1.2.1;

ROM32K load ola.hack,
set reset 1, set rxStrobe 0, set rxData 0,
tick, tock, tick, tock,
set reset 0,
repeat 160 {
    tick, tock;
}
output;
