// Controlador da PSRAM embutida no GW1NR-9 (HyperRAM, 2 pastilhas de 4 MB).
// Usa só a primeira pastilha: 4 MB = 2M palavras de 16 bits.
//
// Adaptado de PsramController (c) 2022 Feng Zhou, licença Apache-2.0,
// https://github.com/zf3/psram-tang-nano-9k  (ver LICENSE-APACHE.txt).
// Mudanças: OE dos pinos realinhado para a toolchain aberta, reset e CK# da
// memória acionados, passagem segura de clk para clk_p, pedido por palavra com habilitação por byte, 'done' explícito,
// intervalo garantido entre acessos, latência fixa opcional e leitura que
// aceita o dado alinhado em qualquer uma das duas bordas do clock.
//
// Uso: com busy=0, dê um pulso em 'start' com we/be/addr/wdata válidos. 'done'
// fica em 1 por um clock no fim; na leitura, 'rdata' já está válido nele.
// A 54 MHz, uma leitura leva 13 clocks (240 ns), ou 16 se coincidir com o refresh.
module psram #(
    parameter CLK_HZ  = 54_000_000,     // máximo 83 MHz (latência de 3 clocks)
    parameter FIXA    = 0               // 1 = sempre a latência dobrada (3 clocks a mais)
) (
    input  wire        clk,
    input  wire        clk_p,           // clk defasado, para o CK da memória
    input  wire        reset,

    input  wire        start,
    input  wire        we,
    input  wire [1:0]  be,              // bytes a gravar: be[1] = 15..8, be[0] = 7..0
    input  wire [20:0] addr,            // endereço em palavras
    input  wire [15:0] wdata,
    output reg  [15:0] rdata,
    output reg         done = 1'b0,
    output wire        busy,

    output wire        ck,
    output wire        ck_n,
    output wire        cs_n,
    output reg         reset_n = 1'b0,
    inout  wire        rwds,
    inout  wire [7:0]  dq
);
    localparam LAT = 3;
    localparam [2:0] INICIO = 0, CONFIG = 1, LIVRE = 2, LE = 3, GRAVA = 4, PAUSA = 5;
    reg [2:0]  st    = INICIO;
    reg [14:0] espera = 15'd0;                  // 160 us depois de ligar
    localparam [14:0] T_INICIO = CLK_HZ / 1000 * 160 / 1000;

    reg [39:0] cyc   = 40'd0;                   // um bit que anda: conta os clocks
    reg [63:0] sr    = 64'd0;                   // sai pelos dq, 16 bits por clock
    reg        csn   = 1'b1, ck_e = 1'b0, dq_oen = 1'b1;
    reg        rw_oen = 1'b1, rw_r = 1'b0, rw_f = 1'b0;
    reg        ouvindo = 1'b0, meio = 1'b0;
    reg [7:0]  guardado;
    reg [15:0] wd;
    reg [1:0]  wbe;

    wire [7:0] in_r, in_f;
    wire       rwds_r, rwds_f;

    assign busy = (st != LIVRE);

    always @(posedge clk) begin
        done   <= 1'b0;
        cyc    <= {cyc[38:0], 1'b0};
        sr     <= {sr[47:0], 16'd0};
        case (st)
            INICIO: begin
                csn <= 1'b1; ck_e <= 1'b0; dq_oen <= 1'b1; rw_oen <= 1'b1;
                espera  <= espera + 15'd1;
                reset_n <= (espera >= T_INICIO / 16);   // ~10 us em reset, o resto esperando
                if (espera == T_INICIO) begin
                    csn <= 1'b0;
                    cyc <= 40'd1;
                    st  <= CONFIG;
                end
            end
            CONFIG: begin                       // grava CR0: latência 3, fixa ou variável
                if (cyc[0]) begin
                    sr <= {48'h6000_0100_0000, 8'h8F, 4'b1110, FIXA ? 4'hF : 4'h7};
                    dq_oen <= 1'b0;
                    ck_e   <= 1'b1;
                end
                if (cyc[4]) begin ck_e <= 1'b0; csn <= 1'b1; dq_oen <= 1'b1; cyc <= 40'd1; st <= PAUSA; end
            end
            LIVRE:
                if (start) begin
                    //     leitura?  memória, linear  |  linha e coluna alta   |   coluna baixa
                    sr <= {~we, 2'b01, 11'd0, addr[20:3], 13'd0, addr[2:0], 16'd0};
                    wd  <= wdata;
                    wbe <= be;
                    csn <= 1'b0; ck_e <= 1'b1; dq_oen <= 1'b0;
                    ouvindo <= 1'b0; meio <= 1'b0;
                    cyc <= 40'd2;
                    st  <= we ? GRAVA : LE;
                end
            LE: begin
                if (cyc[3]) dq_oen <= 1'b1;
                if (cyc[9]) ouvindo <= 1'b1;
                if (ouvindo) begin              // RWDS 1->0 marca os dois bytes da palavra
                    if (meio)                   begin rdata <= {guardado, in_r}; end
                    else if (rwds_r && !rwds_f) begin rdata <= {in_r, in_f};     end
                    guardado <= in_f;
                    meio     <= rwds_f && !rwds_r;
                    if (meio || (rwds_r && !rwds_f) || cyc[39]) begin   // cyc[39]: a memória não respondeu
                        done <= 1'b1;
                        csn  <= 1'b1; ck_e <= 1'b0; ouvindo <= 1'b0;
                        cyc  <= 40'd1;
                        st   <= PAUSA;
                    end
                end
            end
            GRAVA:
                if (cyc[2 + 2*LAT] || (!FIXA && cyc[2 + LAT] && !rwds_f)) begin
                    rw_oen <= 1'b0;             // na escrita, RWDS = 1 protege o byte
                    rw_r   <= ~wbe[1];
                    rw_f   <= ~wbe[0];
                    sr[63:48] <= wd;
                    done   <= 1'b1;
                    cyc    <= 40'd1;
                    st     <= PAUSA;
                end
            PAUSA: begin                        // CS# alto entre acessos (tRWR)
                csn <= 1'b1; ck_e <= 1'b0; rw_oen <= 1'b1;
                if (cyc[1]) dq_oen <= 1'b1;
                if (cyc[3]) st <= LIVRE;
            end
        endcase
        if (reset) begin
            st <= INICIO; espera <= 15'd0; csn <= 1'b1; ck_e <= 1'b0;
            dq_oen <= 1'b1; rw_oen <= 1'b1; done <= 1'b0;
        end
    end

    // ck_e passa de clk para clk_p pela borda de DESCIDA de clk_p: 3/4 de clock
    // de folga, e depois 1/2 até o ODDR. Direto na subida seria só 1/4, e o
    // nextpnr não acusa: ele não analisa caminhos entre clocks diferentes.
    reg ck_e_p = 1'b0;
    always @(negedge clk_p) ck_e_p <= ck_e;

    // O dado leva 3 clocks para atravessar o ODDR, mas o controle de alta
    // impedância (TX) passa direto (medido na placa, com yosys/nextpnr/apicula).
    // Por isso o TX é atrasado aqui; ele abre 1 clock antes do dado.
    reg [1:0] dq_z_d = 2'b11, rw_z_d = 2'b11;
    reg       dq_tx = 1'b1, rw_tx = 1'b1;
    always @(posedge clk) begin
        dq_z_d <= {dq_z_d[0], dq_oen};
        rw_z_d <= {rw_z_d[0], rw_oen};
        dq_tx  <= dq_z_d[0] & dq_z_d[1];
        rw_tx  <= rw_z_d[0] & rw_z_d[1];
    end

    // Pinos DDR: um byte em cada borda do clock.
    ODDR u_cs (.CLK(clk),   .D0(csn),    .D1(csn),  .TX(1'b0), .Q0(cs_n), .Q1());
    ODDR u_ck (.CLK(clk_p), .D0(ck_e_p),  .D1(1'b0), .TX(1'b0), .Q0(ck),   .Q1());
    ODDR u_cn (.CLK(clk_p), .D0(~ck_e_p), .D1(1'b1), .TX(1'b0), .Q0(ck_n), .Q1());

    wire rw_o, rw_z;
    ODDR u_rw (.CLK(clk), .D0(rw_r), .D1(rw_f), .TX(rw_tx), .Q0(rw_o), .Q1(rw_z));
    assign rwds = rw_z ? 1'bz : rw_o;
    IDDR i_rw (.CLK(clk), .D(rwds), .Q0(rwds_r), .Q1(rwds_f));

    wire [7:0] dq_o, dq_z;
    genvar i;
    generate
        for (i = 0; i < 8; i = i + 1) begin : g_dq
            ODDR u_o (.CLK(clk), .D0(sr[56+i]), .D1(sr[48+i]), .TX(dq_tx), .Q0(dq_o[i]), .Q1(dq_z[i]));
            assign dq[i] = dq_z[i] ? 1'bz : dq_o[i];
            IDDR u_i (.CLK(clk), .D(dq[i]), .Q0(in_r[i]), .Q1(in_f[i]));
        end
    endgenerate
endmodule
