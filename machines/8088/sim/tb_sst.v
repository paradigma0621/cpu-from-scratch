`timescale 1ns/1ps
// Banco de testes da CPU8086 com a suíte SingleStepTests (estado real de um
// Intel 80C86A). Para cada teste (arquivo +vec=...):
//   1. reset por um clock;
//   2. injeta os registradores nos flip-flops (sst_inject.vh, gerado);
//   3. grava a memória do teste;
//   4. roda até o pino QS indicar o 1º byte da instrução SEGUINTE;
//   5. imprime registradores, memória e as escritas feitas.
// Memória: 1 MB; E/S: leituras devolvem FFFFh. Sem estados de espera, a não ser
// com +espera=N: cada ciclo de barramento espera de 0 a N clocks (sorteados) pelo
// ready, com lixo em dataIn até lá, e a escrita só vale no clock com ready=1.
module tb;
    reg clk = 0, reset = 0;
    reg [15:0] dataIn;
    wire [15:0] ad;
    wire [3:0] ahi;
    wire ale, rd, wr, mio, bhe, inta;
    wire [1:0] qs;
    wire ready;

    n2t_CPU8086 dut (.clk(clk), .ce(1'b1), .dataIn(dataIn), .ready(ready), .intr(1'b0),
                     .nmi(1'b0), .reset(reset), .ad(ad), .ahi(ahi), .ale(ale), .rd(rd),
                     .wr(wr), .mio(mio), .bhe(bhe), .inta(inta), .qs(qs));

    integer espera = 0, falta = 0, semente = 1;
    assign ready = (falta == 0);
    initial if (!$value$plusargs("espera=%d", espera)) espera = 0;
    always @(posedge clk)
        if (ale) falta <= (espera == 0) ? 0 : $unsigned($random(semente)) % (espera + 1);
        else if ((rd || wr) && falta > 0) falta <= falta - 1;

    reg [7:0] mem [0:1048575];
    reg [19:0] addr;                  // trava de endereço (8282)
    always @(posedge clk) if (ale) addr <= {ahi, ad};
    wire [19:0] ae = {addr[19:1], 1'b0};
    wire [19:0] ao = {addr[19:1], 1'b1};
    // lido na descida do clock: estável antes da subida que o amostra (fim de T3)
    always @(negedge clk) dataIn <= !ready ? 16'hDEAD : mio ? {mem[ao], mem[ae]} : 16'hFFFF;
    reg logw = 0;
    always @(posedge clk) if (wr && mio && ready) begin
        if (!addr[0]) begin mem[ae] <= ad[7:0]; if (logw) $display("W %05x", ae); end
        if (bhe)      begin mem[ao] <= ad[15:8]; if (logw) $display("W %05x", ao); end
    end

    `include "sst_inject.vh"

    integer fd, r, idx, n, i, a, v, cyc, firsts, k;
    reg [15:0] R [0:13];
    reg [8*8-1:0] tag;
    integer fa [0:4095];

    initial begin
        if (!$value$plusargs("vec=%s", tag)) ;
        fd = $fopen(`VECFILE, "r");
        if (fd == 0) begin $display("ERRO: sem arquivo de vetores"); $finish; end
        while (!$feof(fd)) begin
            r = $fscanf(fd, " T %d\n", idx);
            if (r != 1) begin $fclose(fd); $finish; end
            for (k = 0; k < 14; k = k + 1) r = $fscanf(fd, " %h", R[k]);
            r = $fscanf(fd, " %d", n);
            for (i = 0; i < n; i = i + 1) begin r = $fscanf(fd, " %h %h", a, v); mem[a] = v; end
            r = $fscanf(fd, " %d", n);
            for (i = 0; i < n; i = i + 1) r = $fscanf(fd, " %h", fa[i]);
            // reset por um clock e injeção do estado
            reset = 1; #5 clk = 1; #5 clk = 0; reset = 0;
            inject(R[0], R[1], R[2], R[3], R[4], R[5], R[6], R[7], R[8], R[9], R[10], R[11],
                   R[12], R[13]);
            #1;
            logw = 1; cyc = 0; firsts = 0;
            while (firsts < 2 && cyc < 40000) begin
                #4;
                if (qs == 2'b01) firsts = firsts + 1;
                if (firsts < 2) begin #1 clk = 1; #5 clk = 0; cyc = cyc + 1; end
            end
            logw = 0;
            $display("R %0d %04x %04x %04x %04x %04x %04x %04x %04x %04x %04x %04x %04x %04x %04x %0d",
                     idx, dut.EU_0.RegFile8086_0.ax, dut.EU_0.RegFile8086_0.bx,
                     dut.EU_0.RegFile8086_0.cx, dut.EU_0.RegFile8086_0.dx,
                     dut.BIU_0.SegRegs_0.cs, dut.BIU_0.SegRegs_0.ss, dut.BIU_0.SegRegs_0.ds,
                     dut.BIU_0.SegRegs_0.es, dut.EU_0.RegFile8086_0.sp, dut.EU_0.RegFile8086_0.bp,
                     dut.EU_0.RegFile8086_0.si, dut.EU_0.RegFile8086_0.di, dut.BIU_0.ip,
                     dut.EU_0.FlagsReg_0.flags, cyc);
            for (i = 0; i < n; i = i + 1) $display("M %05x %02x", fa[i], mem[fa[i]]);
            $display("E");
        end
        $finish;
    end
endmodule
