`include "hack_config.vh"
// Topo do computador montado com os SEUS chips (gen/, traduzidos de projects/).
// Mesmas portas de rtl/hack_computer.v (a versão de referência).
//
// Cada instrução Hack leva 2 clocks, porque a BSRAM tem leitura síncrona:
//   phase=0  ROM e memória registram ROM[PC] e M[A]           ("tick")
//   phase=1  ce=1: os DFFs dos seus registradores e a RAM gravam ("tock")
module hack_system (
    input  wire        clk,
    input  wire        reset,
    input  wire [15:0] kbd,
    input  wire        vclk,
    input  wire [12:0] vaddr,
    output wire [15:0] vdata
);
    reg phase = 1'b0;
    always @(posedge clk) phase <= ~phase;

    n2t_Computer u_computer (
        .clk(clk), .ce(phase), .kbd(kbd),
        .vclk(vclk), .vaddr(vaddr), .vdata(vdata),
        .reset(reset)
    );

`ifndef SYNTHESIS
    // Diagnóstico: acusa programas que ultrapassam a memória reduzida.
    localparam MAX_WARN = 20;
    integer warn_count = 0;

    wire [14:0] pc       = u_computer.CPU_0.pc;
    wire [14:0] addressM = u_computer.CPU_0.addressM;
    wire        writeM   = u_computer.CPU_0.writeM;
    wire [15:0] instr    = u_computer.CPU_0.instruction;
    wire        readM    = instr[15] & instr[12];

    task warn(input [8*48-1:0] what, input [15:0] where);
        begin
            warn_count = warn_count + 1;
            if (warn_count <= MAX_WARN)
                $display("AVISO: %0s (endereco %0d / 0x%04h) com PC=%0d", what, where, where, pc);
            if (warn_count == MAX_WARN)
                $display("AVISO: limite de %0d avisos atingido; os demais serao omitidos.", MAX_WARN);
        end
    endtask

    wire in_hole    = (addressM >= `HACK_RAM_WORDS) && (addressM < 15'h4000);
    wire in_invalid = (addressM > 15'h6000);

    always @(posedge clk) begin
        if (phase && !reset) begin
            if (pc >= `HACK_ROM_WORDS)
                warn("PC alem da ROM fisica", {1'b0, pc});
            if (writeM && in_hole)
                warn("escrita alem da RAM fisica", {1'b0, addressM});
            if (readM && in_hole)
                warn("leitura alem da RAM fisica", {1'b0, addressM});
            if ((writeM || readM) && in_invalid)
                warn("acesso a endereco invalido (>0x6000)", {1'b0, addressM});
        end
    end
`endif
endmodule
