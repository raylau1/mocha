// Copyright lowRISC and contributors (COSMIC project).
// Licensed under the Apache License, Version 2.0, see LICENSE for details.
// SPDX-License-Identifier: Apache-2.0
//
// Rollback counter interface:
// Provides a read-only rollback counter register with value provided to the
// Mocha top via a dedicated port.

`include "prim_assert.sv"

module rollback_counter_interface #(
  // AXI4+ATOP request type
  parameter type         axi_req_t    = logic,
  // AXI4+ATOP response type
  parameter type         axi_resp_t   = logic,
  // AXI4+ATOP address width
  parameter int unsigned AxiAddrWidth = 0,
  // AXI4+ATOP data width
  parameter int unsigned AxiDataWidth = 0,
  // AXI4+ATOP ID width
  parameter int unsigned AxiIdWidth   = 0
) (
  // Clock and reset
  input  logic clk_i,
  input  logic rst_ni,

  // Capability AXI interface
  input  axi_req_t  axi_req_i,
  output axi_resp_t axi_resp_o,

  // Key interface port
  input  logic [rollback_counter_interface_pkg::RollbackCounterWidth-1:0] rollback_counter_i
);

  // Derived parameters
  // Width of rollback counter extended to a multiple of AxiDataWidth
  localparam int unsigned RollbackCounterExtendedWidth =
    ((rollback_counter_interface_pkg::RollbackCounterWidth + AxiDataWidth - 1) / AxiDataWidth) * AxiDataWidth;

  // Memory parameters
  localparam int unsigned MemDepth     = RollbackCounterExtendedWidth / AxiDataWidth;
  localparam int unsigned MemAddrWidth = $clog2(MemDepth);

  // Extended width rollback counter
  logic [RollbackCounterExtendedWidth-1:0] rollback_counter_extended;

  // Memory format signals
  logic                        mem_req;
  logic [AxiAddrWidth-1:0]     mem_addr;
  logic                        mem_rvalid;
  logic [AxiDataWidth-1:0]     mem_rdata;
  logic [MemAddrWidth-1:0]     mem_word_addr;

  // Memory containing all fields
  // This will be implemented with wires
  logic [MemDepth-1:0][AxiDataWidth-1:0] memory;

  // 0-extend the rollback counter to the extended width
  if (RollbackCounterExtendedWidth == rollback_counter_interface_pkg::RollbackCounterWidth) begin : gen_no_extend
    assign rollback_counter_extended = rollback_counter_i;
  end else begin : gen_extend
    assign rollback_counter_extended = {
      {(RollbackCounterExtendedWidth - rollback_counter_interface_pkg::RollbackCounterWidth){1'b0}},
      rollback_counter_i
    };
  end

  // Memory space mapping
  always_comb begin
    // Values are 0 by default
    memory = '0;

    // Map the rollback counter to the start of the memory
    for (int i = 0; i < MemDepth; ++i) begin
      memory[i] = rollback_counter_extended[i * AxiDataWidth +: AxiDataWidth];
    end
  end

  // AXI to memory conversion
  axi_to_mem #(
    .axi_req_t  ( axi_req_t    ),
    .axi_resp_t ( axi_resp_t   ),
    .AddrWidth  ( AxiAddrWidth ),
    .DataWidth  ( AxiDataWidth ),
    .IdWidth    ( AxiIdWidth   ),
    .NumBanks   ( 1            )
  ) u_axi_to_mem (
    .clk_i  (clk_i),
    .rst_ni (rst_ni),

    .busy_o     ( ),
    .axi_req_i  (axi_req_i),
    .axi_resp_o (axi_resp_o),

    .mem_req_o    (mem_req),
    .mem_gnt_i    (1'b1),
    .mem_addr_o   (mem_addr),
    .mem_wdata_o  ( ),
    .mem_strb_o   ( ),
    .mem_atop_o   ( ),
    .mem_we_o     ( ),
    .mem_rvalid_i (mem_rvalid),
    .mem_rdata_i  (mem_rdata)
  );

  // Single-cycle read response
  always_ff @(posedge clk_i or negedge rst_ni) begin
    if (!rst_ni) begin
      mem_rvalid <= 1'b0;
    end else begin
      mem_rvalid <= mem_req; // Generate rvalid strobes even for writes
    end
  end

  // Remove base offset and convert byte address to word address
  assign mem_word_addr = mem_addr[$clog2(AxiDataWidth / 8) +: MemAddrWidth];

  // Other bits of the byte address are unused
  logic unused_mem_addr_bits;
  assign unused_mem_addr_bits = |{
    mem_addr[AxiAddrWidth - 1 : $clog2(AxiDataWidth / 8) + MemAddrWidth],
    mem_addr[$clog2(AxiDataWidth / 8) - 1 : 0]
  };

  // Unused byte offset should be zero
  `ASSERT(UnusedLowerAddrZeroed, mem_req |-> mem_addr[$clog2(AxiDataWidth / 8) - 1 : 0] === '0)

  // Memory read logic
  always_ff @ (posedge clk_i) begin
    if (mem_req) begin
      // Always read the current address
      mem_rdata <= memory[mem_word_addr];

      // Writes are ignored
    end
  end

  // Output known assertions
  `ASSERT_KNOWN(AwReadyKnownO_A, axi_resp_o.aw_ready)
  `ASSERT_KNOWN(ArReadyKnownO_A, axi_resp_o.ar_ready)
  `ASSERT_KNOWN(WReadyKnownO_A, axi_resp_o.w_ready)
  `ASSERT_KNOWN(BValidKnownO_A, axi_resp_o.b_valid)
  `ASSERT_KNOWN(RValidKnownO_A, axi_resp_o.r_valid)
  `ASSERT_KNOWN_IF(BKnownO_A, axi_resp_o.b, axi_resp_o.b_valid)
  `ASSERT_KNOWN_IF(RKnownO_A, axi_resp_o.r, axi_resp_o.r_valid)

endmodule
