// Primitivo de simulação do Disk: o "disco dentro da unidade". Guarda a
// imagem de um disco (setores de 512 bytes = 256 palavras de 16 bits).
//   out = palavra <word> do setor <sector>  (leitura combinacional)
//   load: grava <in> nessa palavra na borda do clock
// O conteúdo vem de +disco=<arquivo.img>, lido inteiro no início. Cada
// palavra gravada também vai para o arquivo na hora (o disco persiste).
// Sem +disco, o disco começa zerado e nada é gravado em arquivo.
// A palavra é {byte 2i+1, byte 2i}, little-endian como o barramento do 8086.
// No simulador oficial do nand2tetris, hdl/Disk.hdl faz o papel deste
// arquivo com um RAM16K (só 64 setores, o bastante para os .tst).
module n2t_Disk #(
    parameter MAXBYTES = 2 * 1024 * 1024   // maior imagem aceita: 2 MB
) (
    input  wire        clk,
    input  wire        ce,
    input  wire [15:0] sector,
    input  wire [7:0]  word,
    input  wire [15:0] in,
    input  wire        load,
    output wire [15:0] out
);
    reg [7:0] mem [0:MAXBYTES-1];
    integer i, fd, n;
    reg [4095:0] f;     // nome do arquivo: até 512 caracteres
    wire [31:0] addr = {sector, word, 1'b0};   // endereço do byte baixo

    initial begin
        for (i = 0; i < MAXBYTES; i = i + 1) mem[i] = 8'd0;
        fd = 0;
        if ($value$plusargs("disco=%s", f)) begin
            fd = $fopen(f, "r+b");
            if (fd == 0) begin
                $display("Disk: não consegui abrir %0s", f);
                $finish(1);
            end
            n = $fread(mem, fd);
        end
    end

    assign out = (addr < MAXBYTES) ? {mem[addr + 1], mem[addr]} : 16'd0;

    always @(posedge clk)
        if (ce && load && addr < MAXBYTES) begin
            mem[addr]     <= in[7:0];
            mem[addr + 1] <= in[15:8];
            if (fd != 0) begin
                $fseek(fd, addr, 0);
                $fwrite(fd, "%c%c", in[7:0], in[15:8]);
                $fflush(fd);
            end
        end
endmodule
