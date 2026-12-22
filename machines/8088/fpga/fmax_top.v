// Só para medir a CPU no FPGA: as entradas vêm de um registrador de
// deslocamento alimentado por 1 pino, e as saídas viram 1 bit por XOR.
module fmax_top (input wire clk, input wire din, output reg dout);
    reg [21:0] sh;
    always @(posedge clk) sh <= {sh[20:0], din};
    wire [15:0] ad; wire [3:0] ahi; wire [1:0] qs;
    wire ale, rd, wr, mio, bhe, inta;
    n2t_CPU8086 cpu (.clk(clk), .ce(1'b1), .dataIn(sh[15:0]), .ready(sh[16]),
        .intr(sh[17]), .nmi(sh[18]), .reset(sh[19]),
        .ad(ad), .ahi(ahi), .ale(ale), .rd(rd), .wr(wr), .mio(mio),
        .bhe(bhe), .inta(inta), .qs(qs));
    always @(posedge clk) dout <= ^{ad, ahi, ale, rd, wr, mio, bhe, inta, qs};
endmodule
