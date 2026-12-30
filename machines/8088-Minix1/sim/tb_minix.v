// Banco de testes do ComputerMinix (Verilator). A tela, o teclado e a troca de
// disquetes ficam em sim/console.cpp, que também gera o clock.
//   +rom=<arquivo.bin>      imagem de 64 KB da ROM
//   +disco0= ... +disco3=   os quatro disquetes (ver sim/prims/Disk.v)
//   +roteiro=<arquivo>      o que digitar e esperar; sem ele, usa o terminal
//   +ciclos=N               para depois de N clocks (0 = sem limite)
//   +traco=<arquivo>        anota cada gravação no vídeo, com o clock (tools/testa.py --mesmo)
//   +lento                  temporizador no ritmo do PC (1 contagem a cada 4 clocks)
module tb (input wire clk);
    import "DPI-C" function int  con_inicia(input string roteiro);
    import "DPI-C" function void con_grava(input int ender, input int dado);
    import "DPI-C" function int  con_passo(input int cursor, input int inicio, input longint n);
    import "DPI-C" function int  con_disco();

    reg irq = 0, lento = 0;
    reg [7:0] scan = 0;
    reg [1:0] discoA = 0, discoB = 3, conta = 0;
    reg [15:0] solta = 0;           // a próxima tecla só vem 40 mil clocks depois (8 ms no PC)
    reg [9:0]  mil = 0;
    longint n = 0, ciclos;
    int r, d;
    string roteiro, traco;
    integer ft = 0;
    wire reset = n < 4;
    wire lida, vGrava, txStrobe;
    wire [13:0] vAddr;
    wire [7:0] vData, txData;
    wire [15:0] cursor, inicio, forma;

    n2t_ComputerMinix dut (.clk(clk), .ce(1'b1), .reset(reset), .timerHold(lento && conta != 0),
        .discoA(discoA), .discoB(discoB), .scan(scan), .teclaIrq(irq), .rxData(8'd0), .rxStrobe(1'b0),
        .teclaLida(lida), .vGrava(vGrava), .vAddr(vAddr), .vData(vData), .cursor(cursor),
        .inicio(inicio), .forma(forma), .txData(txData), .txStrobe(txStrobe));

    initial begin
        if (!$value$plusargs("ciclos=%d", ciclos)) ciclos = 0;
        lento = $test$plusargs("lento") != 0;
        if ($value$plusargs("traco=%s", traco)) ft = $fopen(traco, "w");
        roteiro = "";
        r = $value$plusargs("roteiro=%s", roteiro);
        if (con_inicia(roteiro) != 0) $finish(1);
    end

    always @(posedge clk) begin
        n     <= n + 1;
        conta <= conta + 2'd1;
        if (vGrava) con_grava({18'd0, vAddr}, {24'd0, vData});
        if (vGrava && ft != 0) $fdisplay(ft, "%0d %h %h", n, vAddr, vData);
        if (txStrobe) begin $write("%c", txData); $fflush; end

        // a tecla fica na porta até a CPU ler
        if (irq && lida) begin irq <= 0; solta <= 16'd40000; end
        else if (solta != 0) solta <= solta - 16'd1;
        mil <= mil == 10'd999 ? 10'd0 : mil + 10'd1;
        if (mil == 0) begin
            // devolve: -1 nada, -2 sair, -3 roteiro falhou, >= 0 código de tecla
            r = con_passo({16'd0, cursor}, {16'd0, inicio}, (irq || solta != 0) ? -n - 1 : n);
            if (r == -2) $finish(0);
            else if (r == -3) begin $display("ROTEIRO FALHOU"); $finish(1); end
            else if (r >= 0) begin scan <= r[7:0]; irq <= 1; end
            d = con_disco();
            discoA <= d[1:0];
            discoB <= d[3:2];
        end
        if (ciclos != 0 && n == ciclos) begin
            $display("\n(fim dos %0d clocks)", ciclos);
            $finish(0);
        end
    end
endmodule
