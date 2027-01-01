`timescale 1ns / 1ps
// FT601 245 synchronous FIFO master (32-bit).
// Active-low FT601 strobes keep Alchitry port names: ft_rxf, ft_txe, ft_oe,
// ft_rd, ft_wr.
//
// Pads are registered (DATA/BE/RXF/TXE in fabric FFs; OE/RD/WR/DATA/BE out
// in IOB). The FSM never looks at a live pad.
//
// Byte enables (FTDI 32-bit 245, little-endian USB):
//   BE[0] valid -> DATA[7:0]   = USB byte 0 of the 32-bit word
//   BE[1] valid -> DATA[15:8]  = USB byte 1
//   BE[2] valid -> DATA[23:16] = USB byte 2
//   BE[3] valid -> DATA[31:24] = USB byte 3
// 1 = that byte is part of the transfer; 0 = unused. Host bulk tools in
// this repo always send/expect 4-byte words (BE=0xF on TX).
//
// Labs-V2 ft.luc compiles to combinational always @* plus a state dff:
//   DATA/BE = TX FIFO dout whenever not reading (IDLE and WRITE)
//   ft_wr   = write_fifo.empty only while state.q == WRITE (else 1)
// IOB FFs then sample that combo. WR therefore falls one ft_clk after
// DATA is already on the bus -- no extra SETUP state. WRITE bursts until
// TXE or empty, like ft.luc.
// ALWAYS_DRIVE: TX-only never RD, so never Z (OBUF). OBUFT T-to-O was WNS.
//
// DS_FT600Q / AN_386 / AN_412: 245 one-channel FIFO is 4 KiB * 2 ping-pong.
// Write the 4 KiB as one transaction (1024 x 32-bit, BE=0xF), then raise WR
// and wait TXE. TN_191 Fig.12: a word with TXE_N=1 is not received. ubfx /
// CoLA / FPGA-ftdi245fifo: fixed-size bursts so TXE cannot change mid-block.
module ft601_sync_fifo #(
    parameter ALWAYS_DRIVE = 0,
    parameter TX_BURST_WORDS = 1024
) (
    input  wire        ft_clk,
    input  wire        rst,

    inout  wire [31:0] ft_data,
    inout  wire [3:0]  ft_be,
    input  wire        ft_rxf,
    input  wire        ft_txe,
    output wire        ft_oe,
    output wire        ft_rd,
    output wire        ft_wr,

    output wire [31:0] rx_data,
    output wire [3:0]  rx_be,
    output wire        rx_valid,
    input  wire        rx_ready,

    input  wire [31:0] tx_data,
    input  wire [3:0]  tx_be,
    input  wire        tx_valid,
    output wire        tx_ready,

    // Pad the FT601 IN buffer up to the next 4 KiB boundary so a short
    // tail (QUERY status, dump remainder) is released to the host.
    input  wire        tx_flush,
    output wire        tx_aligned
);

    localparam ST_IDLE  = 2'd0;
    localparam ST_OE    = 2'd1;
    localparam ST_READ  = 2'd2;
    localparam ST_WRITE = 2'd3;

    (* IOB = "FALSE" *) reg        rxf_r;
    (* IOB = "FALSE" *) reg        txe_r;
    (* IOB = "FALSE" *) reg [31:0] data_i_r;
    (* IOB = "FALSE" *) reg [3:0]  be_i_r;

    (* IOB = "TRUE" *) reg        oe_n_r;
    (* IOB = "TRUE" *) reg        rd_n_r;
    (* IOB = "TRUE" *) reg        wr_n_r;
    (* IOB = "TRUE" *) reg        data_oe_r;
    (* IOB = "TRUE" *) reg [31:0] data_o_r;
    (* IOB = "TRUE" *) reg [3:0]  be_o_r;

    assign ft_oe = oe_n_r;
    assign ft_rd = rd_n_r;
    assign ft_wr = wr_n_r;

    wire [31:0] data_pad_i;
    wire [3:0]  be_pad_i;
    wire        pad_t = ~data_oe_r;

    generate
        if (ALWAYS_DRIVE) begin : g_drive
            assign ft_data   = data_o_r;
            assign ft_be     = be_o_r;
            assign data_pad_i = ft_data;
            assign be_pad_i   = ft_be;
        end else begin : g_iobuf
            // Explicit IOBUF so global synthesis keeps 32+4 bidirectional
            // pads. Inferred `?: 1'bz` was stripped to OBUF under OOC
            // (Synth 8-5799). Icarus has no UNISIM, so keep a behavioral
            // tristate there.
            genvar gi;
            for (gi = 0; gi < 32; gi = gi + 1) begin : g_data
`ifdef ICARUS
                assign ft_data[gi]    = data_oe_r ? data_o_r[gi] : 1'bz;
                assign data_pad_i[gi] = ft_data[gi];
`else
                IOBUF u_data_iobuf (
                    .I  (data_o_r[gi]),
                    .O  (data_pad_i[gi]),
                    .T  (pad_t),
                    .IO (ft_data[gi])
                );
`endif
            end
            for (gi = 0; gi < 4; gi = gi + 1) begin : g_be
`ifdef ICARUS
                assign ft_be[gi]    = data_oe_r ? be_o_r[gi] : 1'bz;
                assign be_pad_i[gi] = ft_be[gi];
`else
                IOBUF u_be_iobuf (
                    .I  (be_o_r[gi]),
                    .O  (be_pad_i[gi]),
                    .T  (pad_t),
                    .IO (ft_be[gi])
                );
`endif
            end
        end
    endgenerate

    always @(posedge ft_clk) begin
        if (rst) begin
            rxf_r    <= 1'b1;
            txe_r    <= 1'b1;
            data_i_r <= 32'd0;
            be_i_r   <= 4'h0;
        end else begin
            rxf_r    <= ft_rxf;
            txe_r    <= ft_txe;
            data_i_r <= data_pad_i;
            be_i_r   <= be_pad_i;
        end
    end

    reg [1:0]  state;
    reg        rd_armed;
    reg        rx_valid_r;
    reg [31:0] rx_data_r;
    reg [3:0]  rx_be_r;

    assign rx_valid = rx_valid_r;
    assign rx_data  = rx_data_r;
    assign rx_be    = rx_be_r;

    wire reading = (state == ST_OE) || (state == ST_READ);
    wire writing = (state == ST_WRITE);

    reg [10:0] burst_w;
    wire burst_room = (burst_w < TX_BURST_WORDS[10:0]);

    // End the 4 KiB transaction by count (not TXE). Gate WR from the
    // fabric-registered TXE sample so ft_txe is not a combo input path
    // into capture CE (lock_idx_r) at 100 MHz. DATA is still registered
    // one cycle before WR (Lucid DATA-before-WR). IOB WR; combo WR is
    // WNS -6.5 ns.
    reg  [10:0] fill_w;      // words written into the current 4 KiB FT601 IN buffer
    reg  [11:0] pad_left;    // pad words still to schedule in this flush
    reg         pad_started;
    reg         flush_d;
    // The registered WR pipeline loses the last two pad words, so schedule
    // two extra pad words past the 4 KiB boundary.
    wire        pad_active = pad_started && (pad_left != 12'd0);
    wire        wr_valid   = pad_active || tx_valid;
    assign tx_aligned = !tx_flush || (flush_d && ((fill_w == 11'd0 && !pad_started) ||
                                                  (pad_started && pad_left == 12'd0)));

    wire can_wr    = writing && wr_valid && burst_room && (txe_r == 1'b0) && !rst;
    wire wr_n_c    = can_wr ? 1'b0 : 1'b1;
    wire reading_z = reading && !ALWAYS_DRIVE;
    wire data_oe_c = ~reading_z;
    wire oe_n_c    = (state == ST_OE)   ? 1'b0 :
                     (state == ST_READ) ? ~rx_ready : 1'b1;
    wire rd_n_c    = (state == ST_READ) ? ~rx_ready : 1'b1;

    assign tx_ready = can_wr && !pad_active;

    wire want_read  = (rxf_r == 1'b0) && rx_ready;
    wire want_write = (txe_r == 1'b0) && wr_valid;

    always @(posedge ft_clk) begin
        if (rst) begin
            oe_n_r    <= 1'b1;
            rd_n_r    <= 1'b1;
            wr_n_r    <= 1'b1;
            data_oe_r <= ALWAYS_DRIVE ? 1'b1 : 1'b0;
            data_o_r  <= 32'd0;
            be_o_r    <= 4'hF;
        end else begin
            oe_n_r    <= oe_n_c;
            rd_n_r    <= rd_n_c;
            wr_n_r    <= wr_n_c;
            data_oe_r <= data_oe_c;
            data_o_r  <= pad_active ? 32'd0 : tx_data;
            be_o_r    <= tx_be;
        end
    end

    always @(posedge ft_clk) begin
        if (rst) begin
            fill_w      <= 11'd0;
            pad_left    <= 12'd0;
            pad_started <= 1'b0;
            flush_d     <= 1'b0;
        end else begin
            flush_d <= tx_flush;
            if (can_wr)
                fill_w <= (fill_w == TX_BURST_WORDS[10:0] - 11'd1) ? 11'd0 : fill_w + 11'd1;
            if (!tx_flush) begin
                pad_started <= 1'b0;
                pad_left    <= 12'd0;
            end else if (!pad_started && flush_d && fill_w != 11'd0) begin
                pad_started <= 1'b1;
                pad_left    <= (TX_BURST_WORDS[11:0] - {1'b0, fill_w}) + 12'd2;
            end else if (pad_active && can_wr) begin
                pad_left <= pad_left - 12'd1;
            end
        end
    end

    always @(posedge ft_clk) begin
        if (rst) begin
            state      <= ST_IDLE;
            rd_armed   <= 1'b0;
            burst_w    <= 11'd0;
            rx_valid_r <= 1'b0;
            rx_data_r  <= 32'd0;
            rx_be_r    <= 4'h0;
        end else begin
            rx_valid_r <= 1'b0;
            if (!writing)
                burst_w <= 11'd0;
            else if (can_wr)
                burst_w <= burst_w + 1'b1;

            case (state)
                ST_IDLE: begin
                    rd_armed <= 1'b0;
                    if (want_read)
                        state <= ST_OE;
                    else if (want_write)
                        state <= ST_WRITE;
                end

                ST_OE: begin
                    rd_armed <= 1'b0;
                    state    <= ST_READ;
                end

                ST_READ: begin
                    if (!rd_armed) begin
                        rd_armed <= 1'b1;
                        state    <= ST_READ;
                    end else if (rxf_r == 1'b0) begin
                        rx_valid_r <= 1'b1;
                        rx_data_r  <= data_i_r;
                        rx_be_r    <= be_i_r;
                        if (rx_ready)
                            state <= ST_READ;
                        else begin
                            rd_armed <= 1'b0;
                            state    <= ST_IDLE;
                        end
                    end else begin
                        rd_armed <= 1'b0;
                        state    <= ST_IDLE;
                    end
                end

                ST_WRITE: begin
                    if (txe_r || !wr_valid || !burst_room)
                        state <= ST_IDLE;
                    else
                        state <= ST_WRITE;
                end

                default: state <= ST_IDLE;
            endcase
        end
    end

endmodule
