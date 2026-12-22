// Codificador TMDS (DVI 1.0): 8 bits de cor -> 10 bits por pixel.
//   de=1  dado de cor, com poucas transições e equilíbrio entre zeros e uns
//   de=0  um dos 4 símbolos de controle, escolhido por ctrl = {vsync, hsync}
// Latência: 2 clocks. O bit 0 de 'q' é o primeiro a sair no cabo.
module tmds_encoder (
    input  wire       clk,
    input  wire       de,
    input  wire [1:0] ctrl,
    input  wire [7:0] d,
    output reg  [9:0] q = 10'b1101010100
);
    function [3:0] ones(input [7:0] v);
        ones = {3'd0, v[0]} + {3'd0, v[1]} + {3'd0, v[2]} + {3'd0, v[3]}
             + {3'd0, v[4]} + {3'd0, v[5]} + {3'd0, v[6]} + {3'd0, v[7]};
    endfunction

    // Etapa 1: encadeia os bits com XOR ou XNOR, o que der menos transições.
    wire [3:0] n1d      = ones(d);
    wire       use_xnor = (n1d > 4'd4) || (n1d == 4'd4 && !d[0]);
    wire [8:0] m;
    assign m[0] = d[0];
    genvar i;
    generate
        for (i = 1; i < 8; i = i + 1) begin : chain
            assign m[i] = m[i-1] ^ d[i] ^ use_xnor;
        end
    endgenerate
    assign m[8] = ~use_xnor;

    reg [8:0] qm     = 9'd0;
    reg       de_q   = 1'b0;
    reg [1:0] ctrl_q = 2'b00;
    always @(posedge clk) begin
        qm     <= m;
        de_q   <= de;
        ctrl_q <= ctrl;
    end

    // Etapa 2: inverte ou não o byte para manter o saldo (uns - zeros) perto de 0.
    reg  signed [4:0] saldo = 5'sd0;
    wire signed [4:0] diff  = $signed({ones(qm[7:0]), 1'b0}) - 5'sd8;   // uns - zeros do byte
    wire neutro  = (saldo == 5'sd0) || (diff == 5'sd0);
    wire inverte = neutro ? ~qm[8] : (saldo[4] == diff[4]);

    always @(posedge clk) begin
        if (!de_q) begin
            saldo <= 5'sd0;
            case (ctrl_q)
                2'b00: q <= 10'b1101010100;
                2'b01: q <= 10'b0010101011;
                2'b10: q <= 10'b0101010100;
                2'b11: q <= 10'b1010101011;
            endcase
        end else begin
            q <= {inverte, qm[8], qm[7:0] ^ {8{inverte}}};
            if (neutro)       saldo <= qm[8] ? saldo + diff : saldo - diff;
            else if (inverte) saldo <= saldo - diff + (qm[8] ? 5'sd2 : 5'sd0);
            else              saldo <= saldo + diff - (qm[8] ? 5'sd0 : 5'sd2);
        end
    end
endmodule
