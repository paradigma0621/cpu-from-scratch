// DRegister: no curso é um chip pronto, idêntico a Register (só muda o nome,
// para o simulador mostrar o registrador). Aqui ele usa o SEU Register.
module n2t_DRegister (
    input  wire        clk,
    input  wire        ce,
    input  wire [15:0] in,
    input  wire        load,
    output wire [15:0] out
);
    n2t_Register u_reg (.clk(clk), .ce(ce), .in(in), .load(load), .out(out));
endmodule
