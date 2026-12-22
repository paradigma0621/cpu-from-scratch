// Transmissor UART 8N1. Com busy=0, um pulso em 'go' envia 'data'.
module uart_tx #(
    parameter CLKS_PER_BIT = 81
) (
    input  wire       clk,
    input  wire       go,
    input  wire [7:0] data,
    output wire       tx,
    output wire       busy
);
    reg [9:0]  sr   = 10'h3FF;
    reg [3:0]  bits = 4'd0;
    reg [11:0] cnt  = 12'd0;
    assign tx   = sr[0];
    assign busy = (bits != 4'd0);
    always @(posedge clk)
        if (!busy) begin
            if (go) begin sr <= {1'b1, data, 1'b0}; bits <= 4'd10; cnt <= 12'd0; end
        end else if (cnt == CLKS_PER_BIT - 1) begin
            cnt <= 12'd0; sr <= {1'b1, sr[9:1]}; bits <= bits - 4'd1;
        end else
            cnt <= cnt + 12'd1;
endmodule
