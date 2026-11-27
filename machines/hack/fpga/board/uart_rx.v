// Receptor UART 8N1 (8 bits de dados, sem paridade, 1 stop bit).
// 'valid' fica em 1 por um clock quando 'data' recebe um byte novo.
module uart_rx #(
    parameter CLKS_PER_BIT = 234          // 27 MHz / 115200 baud
) (
    input  wire       clk,
    input  wire       rx,
    output reg        valid = 1'b0,
    output reg  [7:0] data  = 8'd0
);
    // Sincroniza a entrada assíncrona com o clock (evita metaestabilidade).
    reg [1:0] sync = 2'b11;
    always @(posedge clk) sync <= {sync[0], rx};
    wire r = sync[1];

    localparam IDLE = 2'd0, START = 2'd1, DATA = 2'd2, STOP = 2'd3;
    reg [1:0]  state = IDLE;
    reg [15:0] cnt   = 16'd0;
    reg [2:0]  bitn  = 3'd0;

    always @(posedge clk) begin
        valid <= 1'b0;
        case (state)
            IDLE:
                if (!r) begin                       // borda de descida = start bit
                    state <= START;
                    cnt   <= 16'd0;
                end
            START:                                   // confere no meio do start bit
                if (cnt == CLKS_PER_BIT / 2) begin
                    cnt   <= 16'd0;
                    bitn  <= 3'd0;
                    state <= r ? IDLE : DATA;
                end else
                    cnt <= cnt + 16'd1;
            DATA:                                    // amostra no meio de cada bit (LSB primeiro)
                if (cnt == CLKS_PER_BIT - 1) begin
                    cnt  <= 16'd0;
                    data <= {r, data[7:1]};
                    if (bitn == 3'd7) state <= STOP;
                    bitn <= bitn + 3'd1;
                end else
                    cnt <= cnt + 16'd1;
            STOP:
                if (cnt == CLKS_PER_BIT - 1) begin
                    state <= IDLE;
                    valid <= r;                      // descarta byte sem stop bit
                end else
                    cnt <= cnt + 16'd1;
        endcase
    end
endmodule
