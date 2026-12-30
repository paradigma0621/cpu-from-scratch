// Peças rápidas para a simulação: as mesmas portas, multiplexadores, somadores,
// registradores e a memória, escritos direto em Verilog em vez de Nand por Nand.
// Só o tools/minix.py usa (sem --portas), no lugar dos módulos de mesmo nome traduzidos
// dos .hdl. Os chips do computador (CPU, 765, DMA, PIC...) continuam vindo dos .hdl.
// tools/testa.py --mesmo confere que os dois jeitos dão o mesmo resultado, clock a clock.
module n2t_Not (input wire in, output wire out);                      assign out = ~in; endmodule
module n2t_And (input wire a, input wire b, output wire out);         assign out = a & b; endmodule
module n2t_Or  (input wire a, input wire b, output wire out);         assign out = a | b; endmodule
module n2t_Xor (input wire a, input wire b, output wire out);         assign out = a ^ b; endmodule
module n2t_Mux (input wire a, input wire b, input wire sel, output wire out);
    assign out = sel ? b : a;
endmodule
module n2t_DMux (input wire in, input wire sel, output wire a, output wire b);
    assign a = in & ~sel;
    assign b = in & sel;
endmodule
module n2t_Not16 (input wire [15:0] in, output wire [15:0] out);      assign out = ~in; endmodule
module n2t_And16 (input wire [15:0] a, input wire [15:0] b, output wire [15:0] out); assign out = a & b; endmodule
module n2t_Or16  (input wire [15:0] a, input wire [15:0] b, output wire [15:0] out); assign out = a | b; endmodule
module n2t_Xor16 (input wire [15:0] a, input wire [15:0] b, output wire [15:0] out); assign out = a ^ b; endmodule
module n2t_Or8Way  (input wire [7:0] in, output wire out);            assign out = |in; endmodule
module n2t_Or16Way (input wire [15:0] in, output wire out);           assign out = |in; endmodule
module n2t_Mux16 (input wire [15:0] a, input wire [15:0] b, input wire sel, output wire [15:0] out);
    assign out = sel ? b : a;
endmodule
module n2t_Mux4Way16 (input wire [15:0] a, input wire [15:0] b, input wire [15:0] c, input wire [15:0] d,
                      input wire [1:0] sel, output wire [15:0] out);
    assign out = sel[1] ? (sel[0] ? d : c) : (sel[0] ? b : a);
endmodule
module n2t_Mux8Way16 (input wire [15:0] a, input wire [15:0] b, input wire [15:0] c, input wire [15:0] d,
                      input wire [15:0] e, input wire [15:0] f, input wire [15:0] g, input wire [15:0] h,
                      input wire [2:0] sel, output wire [15:0] out);
    assign out = sel[2] ? (sel[1] ? (sel[0] ? h : g) : (sel[0] ? f : e))
                        : (sel[1] ? (sel[0] ? d : c) : (sel[0] ? b : a));
endmodule
module n2t_DMux8Way (input wire in, input wire [2:0] sel, output wire a, output wire b, output wire c,
                     output wire d, output wire e, output wire f, output wire g, output wire h);
    assign {h, g, f, e, d, c, b, a} = {7'd0, in} << sel;
endmodule
module n2t_HalfAdder (input wire a, input wire b, output wire sum, output wire carry);
    assign {carry, sum} = {1'b0, a} + {1'b0, b};
endmodule
module n2t_FullAdder (input wire a, input wire b, input wire c, output wire sum, output wire carry);
    assign {carry, sum} = {1'b0, a} + {1'b0, b} + {1'b0, c};
endmodule
module n2t_Add16 (input wire [15:0] a, input wire [15:0] b, output wire [15:0] out);
    assign out = a + b;
endmodule
module n2t_Inc16 (input wire [15:0] in, output wire [15:0] out);      assign out = in + 16'd1; endmodule
module n2t_Bit (input wire clk, input wire ce, input wire in, input wire load, output wire out);
    reg q = 1'b0;
    always @(posedge clk) if (ce && load) q <= in;
    assign out = q;
endmodule
module n2t_Register (input wire clk, input wire ce, input wire [15:0] in, input wire load, output wire [15:0] out);
    reg [15:0] q = 16'd0;
    always @(posedge clk) if (ce && load) q <= in;
    assign out = q;
endmodule
module n2t_Register8 (input wire clk, input wire ce, input wire [7:0] in, input wire load, output wire [7:0] out);
    reg [7:0] q = 8'd0;
    always @(posedge clk) if (ce && load) q <= in;
    assign out = q;
endmodule
module n2t_RegisterW (input wire clk, input wire ce, input wire [15:0] in, input wire loadLo,
                      input wire loadHi, output wire [15:0] out);
    reg [15:0] q = 16'd0;
    always @(posedge clk) if (ce) begin
        if (loadLo) q[7:0]  <= in[7:0];
        if (loadHi) q[15:8] <= in[15:8];
    end
    assign out = q;
endmodule
// 960 KB de RAM num só vetor, em vez de 30 RAM16K e um multiplexador de 32 entradas
module n2t_Memory8088 (input wire clk, input wire ce, input wire [15:0] addr, input wire [3:0] addrHi,
                       input wire [7:0] in, input wire write, output wire [7:0] out);
    reg [7:0] ram [0:983039];
    integer i;
    initial for (i = 0; i < 983040; i = i + 1) ram[i] = 8'd0;
    wire [19:0] e = {addrHi, addr};
    wire        naRom = &addrHi;
    wire [15:0] rom;
    n2t_ROM32K ROM32K_0 (.clk(clk), .address(addr[15:1]), .out(rom));
    always @(posedge clk) if (ce && write && !naRom) ram[e] <= in;
    assign out = naRom ? (addr[0] ? rom[15:8] : rom[7:0]) : ram[e];
endmodule
