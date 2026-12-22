`timescale 1ns/1ps
// Banco de testes do Computer8086 inteiro.
//   +rom=<arquivo.bin>    imagem de 64 KB da ROM (F0000-FFFFF), de tools/monta.py
//   +cycles=N             quantos clocks simular (0 = sem limite)
//   +rx=<arquivo>         bytes "digitados" na serial, um a cada +rxgap clocks,
//                         começando após +rxstart clocks
//   +teclado              depois do +rx, lê o teclado do terminal por
//                         sim/teclado.cpp (DPI-C, só no Verilator); Ctrl+] encerra
// Tudo o que o computador envia pela serial é impresso na saída.
module tb;
    reg clk = 0, reset = 1;
    reg [7:0] rxData = 0;
    reg rxStrobe = 0;
    wire [7:0] txData;
    wire txStrobe;

    n2t_Computer8086 dut (.clk(clk), .ce(1'b1), .reset(reset), .rxData(rxData),
                          .rxStrobe(rxStrobe), .txData(txData), .txStrobe(txStrobe));

`ifdef VERILATOR
    import "DPI-C" function int teclado_inicia();
    import "DPI-C" function int teclado_le();
`endif

    integer cycles, rxgap, rxstart, fd, c;
    reg [63:0] n, ultimo;              // clock atual e o do último byte enviado
    reg [1023:0] rxfile;
    reg [7:0] rxbuf [0:4095];
    integer rxlen = 0, rxpos = 0;
    integer teclado = 0, sair = 0;

    always #5 clk = ~clk;

    always @(posedge clk) if (txStrobe) begin $write("%c", txData); $fflush; end

    initial begin
        if (!$value$plusargs("cycles=%d", cycles)) cycles = 100000;
        if (!$value$plusargs("rxgap=%d", rxgap)) rxgap = 4000;
        if (!$value$plusargs("rxstart=%d", rxstart)) rxstart = 20000;
        if ($value$plusargs("rx=%s", rxfile)) begin
            fd = $fopen(rxfile, "rb");
            c = $fgetc(fd);
            while (c != -1 && rxlen < 4096) begin rxbuf[rxlen] = c; rxlen = rxlen + 1; c = $fgetc(fd); end
            $fclose(fd);
        end
        if ($test$plusargs("teclado")) begin
`ifdef VERILATOR
            teclado = 1;
            c = teclado_inicia();
`else
            $display("+teclado só funciona no Verilator");
            $finish(1);
`endif
        end
        ultimo = 0;
        repeat (3) @(posedge clk);
        #1 reset = 0;
        for (n = 0; !sair && (cycles == 0 || n < cycles); n = n + 1) begin
            @(posedge clk);
            #1;
            rxStrobe = 0;
            if (rxpos < rxlen) begin
                if (n >= rxstart && (n - rxstart) % rxgap == 0) begin
                    rxData = rxbuf[rxpos];
                    rxStrobe = 1;
                    rxpos = rxpos + 1;
                    ultimo = n;
                end
            end else if (teclado && n % 1000 == 0 && n >= rxstart && n - ultimo >= rxgap) begin
`ifdef VERILATOR
                // uma tecla por vez, no máximo uma a cada +rxgap clocks: a UART
                // só guarda um byte, e o resto espera no buffer do terminal
                c = teclado_le();
                if (c >= 0) begin
                    rxData = c[7:0];
                    rxStrobe = 1;
                    ultimo = n;
                end else if (c == -2)
                    sair = 1;
                else if (c == -3)
                    teclado = 0;       // a entrada acabou; segue sem teclado
`endif
            end
        end
        $display("");
        $finish(0);
    end
endmodule
