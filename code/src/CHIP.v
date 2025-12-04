//----------------------------- DO NOT MODIFY THE I/O INTERFACE!! ------------------------------//
module CPU #(                                                                                  //
    parameter BIT_W = 32                                                                        //
)(                                                                                              //
    // clock                                                                                    //
        input               i_clk,                                                              //
        input               i_rst_n,                                                            //
    // instruction memory                                                                       //
        input  [BIT_W-1:0]  i_IMEM_data,                                                        //
        output [BIT_W-1:0]  o_IMEM_addr,                                                        //
        output              o_IMEM_cen,                                                         //
    // data memory                                                                              //
        input               i_DMEM_stall,                                                       //
        input  [BIT_W-1:0]  i_DMEM_rdata,                                                       //
        output              o_DMEM_cen,                                                         //
        output              o_DMEM_wen,                                                         //
        output [BIT_W-1:0]  o_DMEM_addr,                                                        //
        output [BIT_W-1:0]  o_DMEM_wdata,                                                       //
    // finnish procedure                                                                        //
        output              o_finish,                                                           //
    // cache                                                                                    //
        input               i_cache_finish,                                                     //
        output              o_proc_finish                                                       //
);                                                                                              //
//----------------------------- DO NOT MODIFY THE I/O INTERFACE!! ------------------------------//

// ========================================
// RISC-V Instruction Formats
// ========================================
// Opcodes
localparam OP_R_TYPE    = 7'b0110011;  // R-type: ADD, SUB, AND, XOR, MUL
localparam OP_I_TYPE    = 7'b0010011;  // I-type: ADDI, SLLI, SLTI, SRAI
localparam OP_LOAD      = 7'b0000011;  // I-type: LW
localparam OP_STORE     = 7'b0100011;  // S-type: SW
localparam OP_BRANCH    = 7'b1100011;  // B-type: BEQ, BNE, BLT, BGE
localparam OP_JAL       = 7'b1101111;  // J-type: JAL
localparam OP_JALR      = 7'b1100111;  // I-type: JALR
localparam OP_AUIPC     = 7'b0010111;  // U-type: AUIPC
localparam OP_ECALL     = 7'b1110011;  // System: ECALL

// funct3 values
localparam F3_ADD_SUB   = 3'b000;
localparam F3_AND       = 3'b111;
localparam F3_XOR       = 3'b100;
localparam F3_ADDI      = 3'b000;
localparam F3_SLLI      = 3'b001;
localparam F3_SLTI      = 3'b010;
localparam F3_SRAI      = 3'b101;
localparam F3_LW        = 3'b010;
localparam F3_SW        = 3'b010;
localparam F3_BEQ       = 3'b000;
localparam F3_BNE       = 3'b001;
localparam F3_BLT       = 3'b100;
localparam F3_BGE       = 3'b101;
localparam F3_JALR      = 3'b000;

// funct7 values
localparam F7_ADD       = 7'b0000000;
localparam F7_SUB       = 7'b0100000;
localparam F7_MUL       = 7'b0000001;
localparam F7_SRAI      = 7'b0100000;
localparam F7_SLLI      = 7'b0000000;

// ========================================
// Instruction Decode
// ========================================
wire [31:0] inst;
assign inst = i_IMEM_data;

wire [6:0]  opcode;
wire [4:0]  rd, rs1, rs2;
wire [2:0]  funct3;
wire [6:0]  funct7;
wire [31:0] imm_I, imm_S, imm_B, imm_U, imm_J;

assign opcode = inst[6:0];
assign rd     = inst[11:7];
assign funct3 = inst[14:12];
assign rs1    = inst[19:15];
assign rs2    = inst[24:20];
assign funct7 = inst[31:25];

// Immediate generation
assign imm_I = {{20{inst[31]}}, inst[31:20]};
assign imm_S = {{20{inst[31]}}, inst[31:25], inst[11:7]};
assign imm_B = {{19{inst[31]}}, inst[31], inst[7], inst[30:25], inst[11:8], 1'b0};
assign imm_U = {inst[31:12], 12'b0};
assign imm_J = {{11{inst[31]}}, inst[31], inst[19:12], inst[20], inst[30:21], 1'b0};

// ========================================
// Register File
// ========================================
wire        reg_wen;
wire [4:0]  reg_rs1, reg_rs2, reg_rd;
wire [31:0] reg_wdata;
wire [31:0] reg_rdata1, reg_rdata2;

Reg_file reg0(               
    .i_clk  (i_clk),             
    .i_rst_n(i_rst_n), 
    .wen    (reg_wen),          
    .rs1    (reg_rs1),                
    .rs2    (reg_rs2),                
    .rd     (reg_rd),                 
    .wdata  (reg_wdata),             
    .rdata1 (reg_rdata1),           
    .rdata2 (reg_rdata2)
);

assign reg_rs1 = rs1;
assign reg_rs2 = rs2;
assign reg_rd  = rd;

// ========================================
// Control Signals
// ========================================
reg is_R_type, is_I_type, is_load, is_store, is_branch, is_jal, is_jalr, is_auipc, is_ecall;
reg mem_read, mem_write;
reg reg_write;
reg [1:0] wb_sel;  // 0: ALU, 1: MEM, 2: PC+4

always @(*) begin
    is_R_type = (opcode == OP_R_TYPE);
    is_I_type = (opcode == OP_I_TYPE);
    is_load   = (opcode == OP_LOAD);
    is_store  = (opcode == OP_STORE);
    is_branch = (opcode == OP_BRANCH);
    is_jal    = (opcode == OP_JAL);
    is_jalr   = (opcode == OP_JALR);
    is_auipc  = (opcode == OP_AUIPC);
    is_ecall  = (opcode == OP_ECALL);
    
    mem_read  = is_load;
    mem_write = is_store;
    
    // Register write control
    reg_write = is_R_type | is_I_type | is_load | is_jal | is_jalr | is_auipc;
    
    // Write-back source selection
    if (is_load)
        wb_sel = 2'd1;  // Memory data
    else if (is_jal | is_jalr)
        wb_sel = 2'd2;  // PC + 4
    else
        wb_sel = 2'd0;  // ALU result
end

// ========================================
// ALU
// ========================================
reg [31:0] alu_op1, alu_op2;
reg [31:0] alu_result;

always @(*) begin
    // ALU operand 1
    if (is_auipc)
        alu_op1 = PC;
    else
        alu_op1 = reg_rdata1;
    
    // ALU operand 2
    if (is_R_type)
        alu_op2 = reg_rdata2;
    else if (is_I_type | is_load | is_jalr)
        alu_op2 = imm_I;
    else if (is_store)
        alu_op2 = imm_S;
    else if (is_auipc)
        alu_op2 = imm_U;
    else
        alu_op2 = 32'd0;
end

// ALU operation
wire signed [31:0] signed_op1, signed_op2;
assign signed_op1 = alu_op1;
assign signed_op2 = alu_op2;

// For multiplication
wire [63:0] mul_result;
assign mul_result = signed_op1 * signed_op2;

always @(*) begin
    alu_result = 32'd0;
    
    if (is_R_type) begin
        case (funct3)
            F3_ADD_SUB: begin
                if (funct7 == F7_ADD)
                    alu_result = alu_op1 + alu_op2;
                else if (funct7 == F7_SUB)
                    alu_result = alu_op1 - alu_op2;
                else if (funct7 == F7_MUL)
                    alu_result = mul_result[31:0];
            end
            F3_AND: alu_result = alu_op1 & alu_op2;
            F3_XOR: alu_result = alu_op1 ^ alu_op2;
            default: alu_result = 32'd0;
        endcase
    end
    else if (is_I_type) begin
        case (funct3)
            F3_ADDI: alu_result = alu_op1 + alu_op2;
            F3_SLLI: alu_result = alu_op1 << alu_op2[4:0];
            F3_SLTI: alu_result = (signed_op1 < signed_op2) ? 32'd1 : 32'd0;
            F3_SRAI: begin
                if (funct7 == F7_SRAI)
                    alu_result = signed_op1 >>> alu_op2[4:0];
                else
                    alu_result = alu_op1 >> alu_op2[4:0];  // SRLI
            end
            default: alu_result = 32'd0;
        endcase
    end
    else if (is_load | is_store | is_jalr) begin
        alu_result = alu_op1 + alu_op2;
    end
    else if (is_auipc) begin
        alu_result = alu_op1 + alu_op2;
    end
end

// ========================================
// Branch Logic
// ========================================
reg branch_taken;

always @(*) begin
    branch_taken = 1'b0;
    
    if (is_branch) begin
        case (funct3)
            F3_BEQ: branch_taken = (reg_rdata1 == reg_rdata2);
            F3_BNE: branch_taken = (reg_rdata1 != reg_rdata2);
            F3_BLT: branch_taken = ($signed(reg_rdata1) < $signed(reg_rdata2));
            F3_BGE: branch_taken = ($signed(reg_rdata1) >= $signed(reg_rdata2));
            default: branch_taken = 1'b0;
        endcase
    end
end

// ========================================
// Next PC Logic
// ========================================
reg [31:0] next_PC;

always @(*) begin
    if (is_jal)
        next_PC = PC + imm_J;
    else if (is_jalr)
        next_PC = (alu_result) & ~32'd1;  // Clear LSB
    else if (is_branch && branch_taken)
        next_PC = PC + imm_B;
    else
        next_PC = PC + 32'd4;
end

// ========================================
// Write-back Data
// ========================================
reg [31:0] wb_data;

always @(*) begin
    case (wb_sel)
        2'd0: wb_data = alu_result;
        2'd1: wb_data = i_DMEM_rdata;
        2'd2: wb_data = PC + 32'd4;
        default: wb_data = alu_result;
    endcase
end

// ========================================
// Finish Signal (ECALL)
// ========================================
reg finish_reg;
reg finish_reg_nxt;

always @(*) begin
    finish_reg_nxt = finish_reg;
    
    if (is_ecall && !i_DMEM_stall)
        finish_reg_nxt = 1'b1;
end

// ========================================
// Register File Write Enable
// ========================================
// Only write to register file when not stalled and instruction completes
assign reg_wen = reg_write && !i_DMEM_stall && !finish_reg && (rd != 5'd0);
assign reg_wdata = wb_data;

// ========================================
// Memory Interface
// ========================================
assign o_DMEM_cen   = (mem_read | mem_write) && !finish_reg;
assign o_DMEM_wen   = mem_write && !finish_reg;
assign o_DMEM_addr  = alu_result;
assign o_DMEM_wdata = reg_rdata2;

// ========================================
// Instruction Memory Interface
// ========================================
assign o_IMEM_addr = PC;
assign o_IMEM_cen  = 1'b1;

// ========================================
// Finish / Cache Signals
// ========================================
assign o_finish      = finish_reg && i_cache_finish;
assign o_proc_finish = finish_reg;

// ========================================
// PC Register
// ========================================
reg [BIT_W-1:0] PC;

always @(posedge i_clk or negedge i_rst_n) begin
    if (!i_rst_n) begin
        PC <= 32'h00010000; // Do not modify this value!!!
        finish_reg <= 1'b0;
    end
    else begin
        finish_reg <= finish_reg_nxt;
        
        if (!i_DMEM_stall && !finish_reg)
            PC <= next_PC;
    end
end

endmodule