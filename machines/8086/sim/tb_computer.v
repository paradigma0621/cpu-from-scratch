`timescale 1ns/1ps
// Banco de testes do Computer8086 inteiro.
//   +rom=<arquivo.bin>    imagem de 64 KB da ROM (F0000-FFFFF), de tools/monta.py
//   +cycles=N             quantos clocks simular
//   +rx=<arquivo>         bytes "digitados" na serial, um a cada +rxgap clocks,
//                         começando após +rxstart clocks
// Tudo o que o computador envia pela serial é impresso na saída.
module tb;
    reg clk = 0, reset = 1;
    reg [7:0] rxData = 0;
    reg rxStrobe = 0;
    wire [7:0] txData;
    wire txStrobe;

    n2t_Computer8086 dut (.clk(clk), .ce(1'b1), .reset(reset), .rxData(rxData),
                          .rxStrobe(rxStrobe), .txData(txData), .txStrobe(txStrobe));

    integer cycles, rxgap, rxstart, n, fd, c;
    reg [1023:0] rxfile;
    reg [7:0] rxbuf [0:4095];
    integer rxlen = 0, rxpos = 0;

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
        repeat (3) @(posedge clk);
        #1 reset = 0;
        for (n = 0; n < cycles; n = n + 1) begin
            @(posedge clk);
            #1;
            rxStrobe = 0;
            if (rxpos < rxlen && n >= rxstart && (n - rxstart) % rxgap == 0) begin
                rxData = rxbuf[rxpos];
                rxStrobe = 1;
                rxpos = rxpos + 1;
            end
        end
        $display("");
        $finish(0);
    end
endmodule
