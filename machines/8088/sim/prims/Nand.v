// Primitivo do curso: a única porta lógica que não vem de um .hdl seu.
module n2t_Nand (
    input  wire a,
    input  wire b,
    output wire out
);
    assign out = ~(a & b);
endmodule
