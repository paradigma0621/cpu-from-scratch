// Os quatro disquetes ("a gaveta"): 1024 setores de 512 bytes para cada um, dos quais
// um disquete de 360 KB usa 720.
//   out = palavra <word> do setor <sector>  (leitura combinacional)
//   load: grava <in> nessa palavra na borda do clock
// O conteúdo vem de +disco0=<arquivo> ... +disco3=<arquivo>, e cada gravação vai para o
// arquivo na hora. Disquete sem arquivo: em branco, e o que se grava nele se perde.
module n2t_Disk (
    input  wire        clk,
    input  wire        ce,
    input  wire [15:0] sector,
    input  wire [7:0]  word,
    input  wire [15:0] in,
    input  wire        load,
    output wire [15:0] out
);
    localparam CADA = 524288;
    reg [7:0] mem [0:4*CADA-1];
    integer fd [0:3];
    integer i, n;
    reg [4095:0] f;
    wire [20:0] addr = {sector[11:0], word, 1'b0};

    initial begin
        for (i = 0; i < 4*CADA; i = i + 1) mem[i] = 8'd0;
        for (i = 0; i < 4; i = i + 1) fd[i] = 0;
        if ($value$plusargs("disco0=%s", f)) begin fd[0] = $fopen(f, "r+b"); abre(0); end
        if ($value$plusargs("disco1=%s", f)) begin fd[1] = $fopen(f, "r+b"); abre(1); end
        if ($value$plusargs("disco2=%s", f)) begin fd[2] = $fopen(f, "r+b"); abre(2); end
        if ($value$plusargs("disco3=%s", f)) begin fd[3] = $fopen(f, "r+b"); abre(3); end
    end

    task abre(input integer k);
        if (fd[k] == 0) begin
            $display("Disk: não consegui abrir o disquete %0d", k);
            $finish(1);
        end else
            n = $fread(mem, fd[k], k * CADA, CADA);
    endtask

    assign out = {mem[addr + 21'd1], mem[addr]};

    always @(posedge clk)
        if (ce && load) begin
            mem[addr]         <= in[7:0];
            mem[addr + 21'd1] <= in[15:8];
            if (fd[addr[20:19]] != 0) begin
                n = $fseek(fd[addr[20:19]], {13'd0, addr[18:0]}, 0);
                $fwrite(fd[addr[20:19]], "%c%c", in[7:0], in[15:8]);
                $fflush(fd[addr[20:19]]);
            end
        end
endmodule
