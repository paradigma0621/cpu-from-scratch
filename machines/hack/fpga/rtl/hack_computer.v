// Computador Hack (equivalente ao Computer.hdl) adaptado para BSRAM.
//
// Configuração B (Tang Nano 9K, 26 blocos BSRAM de 1K x 16):
//   ROM    12K palavras  -> 12 blocos
//   RAM     6K palavras  ->  6 blocos
//   Screen  8K palavras  ->  8 blocos (512x256, porta dupla)
//
// Temporização: a BSRAM tem leitura síncrona, e a CPU do Hack espera ler
// ROM[PC] e M[A] no mesmo ciclo. Por isso cada instrução leva 2 clocks:
//
//   phase=0  memórias recebem PC e A; na borda que encerra esta fase elas
//            registram ROM[PC] e M[A]                     ("tick")
//   phase=1  instrução e inM estáveis; a CPU calcula; na borda que encerra
//            esta fase A/D/PC são atualizados e a RAM grava ("tock")
//
// Frequência de instruções = f(clk) / 2.
`include "hack_config.vh"
module hack_computer #(
    parameter ROM_WORDS = `HACK_ROM_WORDS,
    parameter RAM_WORDS = `HACK_RAM_WORDS,
    parameter ROM_FILE  = ""
) (
    input  wire        clk,
    input  wire        reset,
    input  wire [15:0] kbd,      // código Hack da tecla pressionada (0 = nenhuma)

    input  wire        vclk,     // porta de vídeo
    input  wire [12:0] vaddr,
    output wire [15:0] vdata
);
    reg phase = 1'b0;
    always @(posedge clk) phase <= ~phase;

    wire [15:0] instruction, inM, outM;
    wire [14:0] pc, addressM;
    wire        writeM, readM;

    hack_rom #(.WORDS(ROM_WORDS), .INIT_FILE(ROM_FILE)) u_rom (
        .clk(clk), .addr(pc), .q(instruction)
    );

    hack_cpu u_cpu (
        .clk(clk), .ce(phase), .reset(reset),
        .inM(inM), .instruction(instruction),
        .outM(outM), .writeM(writeM), .addressM(addressM), .pc(pc), .readM(readM)
    );

    hack_memory #(.RAM_WORDS(RAM_WORDS)) u_mem (
        .clk(clk), .we(writeM & phase), .addr(addressM), .din(outM), .dout(inM),
        .kbd(kbd),
        .vclk(vclk), .vaddr(vaddr), .vdata(vdata)
    );

`ifndef SYNTHESIS
    // ---------------------------------------------------------------
    // Diagnóstico: acusa programas que ultrapassam a memória reduzida.
    // ---------------------------------------------------------------
    localparam MAX_WARN = 20;
    integer warn_count = 0;

    task warn(input [8*48-1:0] what, input [15:0] where);
        begin
            warn_count = warn_count + 1;
            if (warn_count <= MAX_WARN)
                $display("AVISO: %0s (endereco %0d / 0x%04h) com PC=%0d",
                         what, where, where, pc);
            if (warn_count == MAX_WARN)
                $display("AVISO: limite de %0d avisos atingido; os demais serao omitidos.", MAX_WARN);
        end
    endtask

    wire in_hole    = (addressM >= RAM_WORDS) && (addressM < 15'h4000);
    wire in_invalid = (addressM > 15'h6000);

    always @(posedge clk) begin
        if (phase && !reset) begin
            if (pc >= ROM_WORDS)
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
