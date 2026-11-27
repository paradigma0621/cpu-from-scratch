// RAM de porta única com leitura síncrona (mapeia em BSRAM).
// Lê em toda borda de subida sem escrita; escreve quando we=1.
module hack_ram #(
    parameter WORDS = 6144
) (
    input  wire                     clk,
    input  wire                     we,
    input  wire [$clog2(WORDS)-1:0] addr,
    input  wire [15:0]              din,
    output reg  [15:0]              q
);
    reg [15:0] mem [0:WORDS-1];

    // Modo "no_change": numa borda de escrita, q mantém o valor anterior.
    // O hack_computer nunca usa q logo após uma escrita (a borda de leitura
    // seguinte relê), e esse é o único modo que a BSRAM de porta dupla do
    // GW1NR-9 aceita junto com escrita (o Yosys não mapeia "read-first" em DPB).
    always @(posedge clk) begin
        if (we) mem[addr] <= din;
        else    q <= mem[addr];
    end

`ifndef SYNTHESIS
    integer i;
    initial begin
        for (i = 0; i < WORDS; i = i + 1) mem[i] = 16'd0;
        q = 16'd0;
    end
`endif
endmodule
