// Primitivo de simulação do ROM32K (built-in do nand2tetris): 32K palavras de
// 16 bits, leitura combinacional. No computador 8086 é a ROM de 64 KB em
// F0000h-FFFFFh. O conteúdo vem de +rom=<arquivo.bin> (ou INIT_FILE): a imagem
// crua de 64 KB gerada por tools/monta.py, lida byte a byte. A palavra i é
// {byte 2i+1, byte 2i}, little-endian como o barramento do 8086.
module n2t_ROM32K #(
    parameter INIT_FILE = ""
) (
    input  wire        clk,
    input  wire [14:0] address,
    output wire [15:0] out
);
    reg [7:0] mem [0:65535];
    integer i, fd, n;
    reg [4095:0] f;     // nome do arquivo: até 512 caracteres
    initial begin
        for (i = 0; i < 65536; i = i + 1) mem[i] = 8'd0;
        f = 0;
        if (INIT_FILE != "") f = INIT_FILE;
        else if (!$value$plusargs("rom=%s", f)) f = 0;
        if (f != 0) begin
            fd = $fopen(f, "rb");
            if (fd == 0) begin
                $display("ROM32K: não consegui abrir %0s", f);
                $finish(1);
            end
            n = $fread(mem, fd);
            $fclose(fd);
        end
    end
    assign out = {mem[{address, 1'b1}], mem[{address, 1'b0}]};
endmodule
