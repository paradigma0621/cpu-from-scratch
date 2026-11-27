// Gerado por testes/gera_testes.py
load PIC8259.hdl,
output-file PIC8259.out,
compare-to PIC8259.cmp,
output-list irq%X1.2.1 sel%B1.1.1 a0%B1.1.1 wr%B1.1.1 data%X1.2.1 inta%B1.1.1 reset%B1.1.1 intr%B1.1.1 vector%X1.2.1 dataOut%X1.2.1;

set irq %X0, set sel 0, set a0 0, set wr 0, set data %X0, set inta 0, set reset 1, tick, tock, output;
set irq %X0, set sel 1, set a0 1, set wr 1, set data %XEE, set inta 0, set reset 0, tick, tock, output;
set irq %X0, set sel 0, set a0 1, set wr 0, set data %X0, set inta 0, set reset 0, tick, tock, output;
set irq %X10, set sel 0, set a0 0, set wr 0, set data %X0, set inta 0, set reset 0, tick, tock, output;
set irq %X11, set sel 0, set a0 0, set wr 0, set data %X0, set inta 0, set reset 0, tick, tock, output;
set irq %X11, set sel 0, set a0 0, set wr 0, set data %X0, set inta 0, set reset 0, tick, tock, output;
set irq %X11, set sel 0, set a0 0, set wr 0, set data %X0, set inta 1, set reset 0, tick, tock, output;
set irq %X0, set sel 0, set a0 0, set wr 0, set data %X0, set inta 1, set reset 0, tick, tock, output;
set irq %X0, set sel 0, set a0 0, set wr 0, set data %X0, set inta 0, set reset 0, tick, tock, output;
set irq %X0, set sel 1, set a0 0, set wr 1, set data %X0, set inta 0, set reset 0, tick, tock, output;
set irq %X0, set sel 0, set a0 0, set wr 0, set data %X0, set inta 0, set reset 0, tick, tock, output;
set irq %X0, set sel 0, set a0 0, set wr 0, set data %X0, set inta 1, set reset 0, tick, tock, output;
set irq %X0, set sel 0, set a0 0, set wr 0, set data %X0, set inta 1, set reset 0, tick, tock, output;
set irq %X0, set sel 0, set a0 0, set wr 0, set data %X0, set inta 0, set reset 0, tick, tock, output;
set irq %X0, set sel 1, set a0 0, set wr 1, set data %X0, set inta 0, set reset 0, tick, tock, output;
set irq %X1, set sel 0, set a0 0, set wr 0, set data %X0, set inta 0, set reset 0, tick, tock, output;
set irq %X0, set sel 0, set a0 0, set wr 0, set data %X0, set inta 0, set reset 0, tick, tock, output;
set irq %X1, set sel 0, set a0 0, set wr 0, set data %X0, set inta 0, set reset 0, tick, tock, output;
set irq %X0, set sel 0, set a0 0, set wr 0, set data %X0, set inta 1, set reset 0, tick, tock, output;
set irq %X0, set sel 1, set a0 0, set wr 1, set data %X0, set inta 0, set reset 0, tick, tock, output;
set irq %X0, set sel 0, set a0 0, set wr 0, set data %X0, set inta 0, set reset 0, tick, tock, output;
