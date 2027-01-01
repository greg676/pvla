`timescale 1ns / 1ps
// 1024 x 32 FWFT using FIFO36E1. EN_SYN=FALSE (7-series rejects FWFT +
// EN_SYN=TRUE). Independent WRCLK/RDCLK so PVLA can write on samp_clk
// (200 MHz 8ch) and dump on ft_clk. Au ping-pong ties both to ft_clk.
// RDEN is empty-guarded. ADDR lives in the primitive -- TXE must not
// over-advance a fabric read pointer (that was the live skip-4).
module la_fifo36_fwft (
    input  wire        wr_clk,
    input  wire        rd_clk,
    input  wire        rst,
    input  wire [31:0] din,
    input  wire        wr_en,
    output wire        full,
    output wire [31:0] dout,
    input  wire        rd_en,
    output wire        empty
);

`ifdef ICARUS
    // Pointer FWFT: same-clock push+pop is safe (NBA). Depth 1024.
    reg [31:0] mem [0:1023];
    reg [10:0] wptr;
    reg [10:0] rptr;

    wire [10:0] wptr_n = wptr + 11'd1;
    wire [10:0] rptr_n = rptr + 11'd1;

    assign full  = (wptr[10] != rptr[10]) && (wptr[9:0] == rptr[9:0]);
    assign empty = (wptr == rptr);
    assign dout  = mem[rptr[9:0]];

    wire push = wr_en && !full;
    wire pop  = rd_en && !empty;

    always @(posedge wr_clk) begin
        if (rst)
            wptr <= 11'd0;
        else if (push) begin
            mem[wptr[9:0]] <= din;
            wptr           <= wptr_n;
        end
    end

    always @(posedge rd_clk) begin
        if (rst)
            rptr <= 11'd0;
        else if (pop)
            rptr <= rptr_n;
    end
`else
    wire [63:0] do64;
    wire        empty_i;
    wire        full_i;

    assign dout  = do64[31:0];
    assign empty = empty_i;
    assign full  = full_i;

    FIFO36E1 #(
        .ALMOST_EMPTY_OFFSET      (13'h0080),
        .ALMOST_FULL_OFFSET       (13'h0080),
        .DATA_WIDTH               (36),
        .DO_REG                   (1),
        .EN_ECC_READ              ("FALSE"),
        .EN_ECC_WRITE             ("FALSE"),
        .EN_SYN                   ("FALSE"),
        .FIFO_MODE                ("FIFO36"),
        .FIRST_WORD_FALL_THROUGH  ("TRUE"),
        .INIT                     (72'h0),
        .SIM_DEVICE               ("7SERIES"),
        .SRVAL                    (72'h0)
    ) u_fifo (
        .DO             (do64),
        .DOP            (),
        .EMPTY          (empty_i),
        .FULL           (full_i),
        .ALMOSTEMPTY    (),
        .ALMOSTFULL     (),
        .RDCOUNT        (),
        .WRCOUNT        (),
        .WRERR          (),
        .RDERR          (),
        .DBITERR        (),
        .SBITERR        (),
        .ECCPARITY      (),
        .DI             ({32'd0, din}),
        .DIP            (4'd0),
        .RDCLK          (rd_clk),
        .WRCLK          (wr_clk),
        .RDEN           (rd_en && !empty_i),
        .WREN           (wr_en && !full_i),
        .RST            (rst),
        .RSTREG         (1'b0),
        .REGCE          (1'b1),
        .INJECTDBITERR  (1'b0),
        .INJECTSBITERR  (1'b0)
    );
`endif

endmodule
