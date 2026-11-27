// Primitivo de simulação do RAM16K (built-in do nand2tetris): 16K palavras de
// 16 bits, leitura combinacional e escrita na borda do clock (como no
// simulador do curso). O computador 8086 usa 30 destes (960 KB).
module n2t_RAM16K (
    input  wire        clk,
    input  wire        ce,
    input  wire [15:0] in,
    input  wire        load,
    input  wire [13:0] address,
    output wire [15:0] out
);
    reg [15:0] mem [0:16383];
    integer i;
    initial for (i = 0; i < 16384; i = i + 1) mem[i] = 16'd0;
    always @(posedge clk)
        if (ce && load) mem[address] <= in;
    assign out = mem[address];
endmodule
