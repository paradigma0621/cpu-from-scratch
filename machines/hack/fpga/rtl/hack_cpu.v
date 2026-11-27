// CPU do Hack (projeto 5), versão comportamental.
//
// Mesma interface do CPU.hdl, mais:
//   ce    - clock enable: os registradores A, D e PC só mudam numa borda
//           de subida de clk com ce=1 (equivale ao "tock" do simulador).
//   readM - 1 quando a instrução atual lê M (bit 'a' de uma instrução C).
//           Usado apenas para diagnóstico na simulação.
module hack_cpu (
    input  wire        clk,
    input  wire        ce,
    input  wire        reset,
    input  wire [15:0] inM,
    input  wire [15:0] instruction,
    output wire [15:0] outM,
    output wire        writeM,
    output wire [14:0] addressM,
    output wire [14:0] pc,
    output wire        readM
);
    reg [15:0] A  = 16'd0;
    reg [15:0] D  = 16'd0;
    reg [15:0] PC = 16'd0;

    wire       is_c  = instruction[15];
    wire       a_bit = instruction[12];
    wire [5:0] c     = instruction[11:6];
    wire [2:0] d     = instruction[5:3];   // d1=A d2=D d3=M
    wire [2:0] j     = instruction[2:0];   // j1=<0 j2=0 j3=>0

    wire [15:0] alu_out;
    wire        zr, ng;

    hack_alu u_alu (
        .x(D), .y(a_bit ? inM : A),
        .zx(c[5]), .nx(c[4]), .zy(c[3]), .ny(c[2]), .f(c[1]), .no(c[0]),
        .out(alu_out), .zr(zr), .ng(ng)
    );

    wire jump = is_c & ((j[2] & ng) | (j[1] & zr) | (j[0] & ~ng & ~zr));

    assign outM     = alu_out;
    assign writeM   = is_c & d[0];
    assign readM    = is_c & a_bit;
    assign addressM = A[14:0];
    assign pc       = PC[14:0];

    always @(posedge clk) begin
        if (ce) begin
            if (!is_c)     A <= instruction;
            else if (d[2]) A <= alu_out;

            if (is_c & d[1]) D <= alu_out;

            if (reset)     PC <= 16'd0;
            else if (jump) PC <= A;
            else           PC <= PC + 16'd1;
        end
    end
endmodule
