// Memória de vídeo 512x256 1bpp = 8K palavras, porta dupla (BSRAM DPB):
//   porta A (clk)  - CPU, leitura/escrita, igual a hack_ram;
//   porta B (vclk) - controlador de vídeo, só leitura.
// Pixel (linha r, coluna c) = bit (c % 16) da palavra 32*r + c/16 (bit 0 = pixel mais à esquerda).
module hack_screen (
    input  wire        clk,
    input  wire        we,
    input  wire [12:0] addr,
    input  wire [15:0] din,
    output reg  [15:0] q,

    input  wire        vclk,
    input  wire [12:0] vaddr,
    output reg  [15:0] vq
);
    // no_rw_check: ver prims/Screen.v (com clk == vclk economiza 3 blocos de BSRAM).
    (* no_rw_check *)
    reg [15:0] mem [0:8191];

    // Modo "no_change": numa borda de escrita, q mantém o valor anterior.
    // O hack_computer nunca usa q logo após uma escrita (a borda de leitura
    // seguinte relê), e esse é o único modo que a BSRAM de porta dupla do
    // GW1NR-9 aceita junto com escrita (o Yosys não mapeia "read-first" em DPB).
    always @(posedge clk) begin
        if (we) mem[addr] <= din;
        else    q <= mem[addr];
    end

    always @(posedge vclk)
        vq <= mem[vaddr];

`ifndef SYNTHESIS
    integer i;
    initial begin
        for (i = 0; i < 8192; i = i + 1) mem[i] = 16'd0;
        q  = 16'd0;
        vq = 16'd0;
    end
`endif
endmodule
