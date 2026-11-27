// Teclado do Hack pela UART: converte os bytes que um terminal do PC envia em
// códigos do teclado Hack, para a porta implícita 'kbd' do computador.
//
// Um terminal só envia "tecla digitada", nunca "tecla solta". Por isso cada
// tecla fica "pressionada" por HOLD_CYCLES clocks (padrão 100 ms) e depois
// volta a 0. Segurando a tecla, a repetição automática do terminal
// (~30 por segundo) mantém o código sem interrupção.
//
// Mapeamento:
//   32..126 (ASCII imprimível)  -> o mesmo código
//   CR (13) ou LF (10)          -> 128 newline
//   BS (8) ou DEL (127)         -> 129 backspace
//   ESC [ D / A / C / B         -> 130 esquerda / 131 cima / 132 direita / 133 baixo
//   ESC [ H / F (ou 1~ 7~ / 4~ 8~) -> 134 home / 135 end
//   ESC [ 5~ / 6~               -> 136 page up / 137 page down
//   ESC [ 2~ / 3~               -> 138 insert / 139 delete
//   ESC sozinho                 -> 140 esc
//   ESC O P / Q / R / S         -> 141..144 F1..F4
module uart_keyboard #(
    parameter CLKS_PER_BIT = 234,             // 27 MHz / 115200
    parameter HOLD_CYCLES  = 2_700_000,       // 100 ms a 27 MHz
    parameter ESC_CYCLES   = 540_000          // 20 ms: tempo máximo dentro de uma sequência ESC
) (
    input  wire        clk,
    input  wire        rx,
    output reg  [15:0] kbd = 16'd0
);
    wire       v;
    wire [7:0] b;
    uart_rx #(.CLKS_PER_BIT(CLKS_PER_BIT)) u_rx (.clk(clk), .rx(rx), .valid(v), .data(b));

    function [7:0] ascii_key(input [7:0] c);
        if (c == 8'd13 || c == 8'd10)      ascii_key = 8'd128;
        else if (c == 8'd8 || c == 8'd127) ascii_key = 8'd129;
        else if (c >= 8'd32 && c < 8'd127) ascii_key = c;
        else                               ascii_key = 8'd0;
    endfunction

    function [7:0] tilde_key(input [7:0] digit);
        case (digit)
            "1", "7": tilde_key = 8'd134;
            "4", "8": tilde_key = 8'd135;
            "5":      tilde_key = 8'd136;
            "6":      tilde_key = 8'd137;
            "2":      tilde_key = 8'd138;
            "3":      tilde_key = 8'd139;
            default:  tilde_key = 8'd0;
        endcase
    endfunction

    function [7:0] csi_key(input [7:0] c);       // ESC [ <letra>
        case (c)
            "A": csi_key = 8'd131;
            "B": csi_key = 8'd133;
            "C": csi_key = 8'd132;
            "D": csi_key = 8'd130;
            "H": csi_key = 8'd134;
            "F": csi_key = 8'd135;
            default: csi_key = 8'd0;
        endcase
    endfunction

    localparam S_NORMAL = 3'd0, S_ESC = 3'd1, S_CSI = 3'd2, S_TILDE = 3'd3, S_SS3 = 3'd4;
    reg [2:0]  st    = S_NORMAL;
    reg [7:0]  digit = 8'd0;
    reg [31:0] hold  = 32'd0;
    reg [31:0] tmo   = 32'd0;
    reg [7:0]  press;                              // tecla a registrar neste clock (0 = nenhuma)

    always @(*) begin
        press = 8'd0;
        if (st == S_ESC && !v && tmo == 32'd0) press = 8'd140;     // ESC sozinho
        if (v) begin
            case (st)
                S_NORMAL: press = (b == 8'h1B) ? 8'd0 : ascii_key(b);
                S_ESC:    press = (b == "[" || b == "O") ? 8'd0 : 8'd140;
                S_CSI:    press = (b >= "0" && b <= "9") ? 8'd0 : csi_key(b);
                S_TILDE:  press = (b == "~") ? tilde_key(digit) : 8'd0;
                S_SS3:    press = (b >= "P" && b <= "S") ? (8'd141 + (b - "P")) : 8'd0;
                default:  press = 8'd0;
            endcase
        end
    end

    always @(posedge clk) begin
        // Solta a tecla quando o tempo acaba.
        if (hold != 32'd0) hold <= hold - 32'd1;
        else               kbd  <= 16'd0;

        // Máquina de estados das sequências ESC.
        if (st != S_NORMAL && tmo != 32'd0) tmo <= tmo - 32'd1;
        if (v) begin
            case (st)
                S_NORMAL: if (b == 8'h1B) begin st <= S_ESC; tmo <= ESC_CYCLES; end
                S_ESC:    st <= (b == "[") ? S_CSI : (b == "O") ? S_SS3 : S_NORMAL;
                S_CSI:    if (b >= "0" && b <= "9") begin st <= S_TILDE; digit <= b; end
                          else st <= S_NORMAL;
                default:  st <= S_NORMAL;
            endcase
            if (st != S_NORMAL) tmo <= ESC_CYCLES;
        end else if (st != S_NORMAL && tmo == 32'd0)
            st <= S_NORMAL;                          // sequência interrompida

        if (press != 8'd0) begin
            kbd  <= {8'd0, press};
            hold <= HOLD_CYCLES;
        end
    end
endmodule
