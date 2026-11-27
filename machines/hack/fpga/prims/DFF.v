// Primitivo do curso. No HDL o clock é invisível; aqui ele vira as portas
// implícitas clk e ce (o flip-flop só muda numa borda de clk com ce=1, ou seja,
// na fase de "commit" de cada instrução — ver top/hack_system.v).
module n2t_DFF (
    input  wire clk,
    input  wire ce,
    input  wire in,
    output reg  out
);
    initial out = 1'b0;
    always @(posedge clk)
        if (ce) out <= in;
endmodule
