module Cache#(
        parameter BIT_W = 32,
        parameter ADDR_W = 32
    )(
        input i_clk,
        input i_rst_n,
        // processor interface
            input i_proc_cen,
            input i_proc_wen,
            input [ADDR_W-1:0] i_proc_addr,
            input [BIT_W-1:0]  i_proc_wdata,
            output [BIT_W-1:0] o_proc_rdata,
            output o_proc_stall,
            input i_proc_finish,
            output o_cache_finish,
        // memory interface
            output o_mem_cen,
            output o_mem_wen,
            output [ADDR_W-1:0] o_mem_addr,
            output [BIT_W*4-1:0]  o_mem_wdata,
            input [BIT_W*4-1:0] i_mem_rdata,
            input i_mem_stall,
            output o_cache_available,
        // others
        input  [ADDR_W-1: 0] i_offset
    );

    // ======================================
    // Cache Configuration
    // Direct-mapped, 8 sets, 4 words/block (128 bits/block)
    // ======================================
    localparam NUM_SETS = 8;
    localparam TAG_W = 25;
    localparam INDEX_W = 3;
    localparam BOFF_W = 2;

    // ======================================
    // FSM States
    // ======================================
    localparam S_IDLE       = 3'd0;
    localparam S_WRITEBACK  = 3'd1;
    localparam S_ALLOCATE   = 3'd2;
    localparam S_FLUSH      = 3'd3;
    localparam S_FLUSH_WB   = 3'd4;
    localparam S_DONE       = 3'd5;
    localparam S_UNCACHED   = 3'd6;  // For uncacheable accesses
    
    reg [2:0] state;

    // ======================================
    // Cache Storage (Direct-mapped - only one way)
    // ======================================
    reg               valid   [0:NUM_SETS-1];
    reg               dirty   [0:NUM_SETS-1];
    reg [TAG_W-1:0]   tag     [0:NUM_SETS-1];
    reg [127:0]       data    [0:NUM_SETS-1];

    // ======================================
    // Saved request
    // ======================================
    reg               req_wen;
    reg [ADDR_W-1:0]  req_addr;
    reg [BIT_W-1:0]   req_wdata;
    
    reg [3:0] flush_cnt;
    reg mem_op_active;
    reg uncached_mode;  // Flag for uncached access
    reg result_ready;   // Flag to indicate uncached result is ready

    // ======================================
    // Block-aligned address and boundary check
    // ======================================
    wire [ADDR_W-1:0] block_aligned_addr = {i_proc_addr[31:4], 4'b0000};
    
    // Check if block would start before the memory offset
    wire block_crosses_boundary = (block_aligned_addr < i_offset);
    
    // ======================================
    // Address decode (combinational, based on input or saved address)
    // ======================================
    wire [ADDR_W-1:0] check_addr = (state == S_IDLE) ? i_proc_addr : req_addr;
    wire [TAG_W-1:0]   addr_tag  = check_addr[31:7];
    wire [INDEX_W-1:0] addr_idx  = check_addr[6:4];
    wire [BOFF_W-1:0]  addr_boff = check_addr[3:2];
    
    // ======================================
    // Hit detection (combinational)
    // ======================================
    wire cache_hit = valid[addr_idx] && (tag[addr_idx] == addr_tag);

    // ======================================
    // Stall logic (combinational!)
    // ======================================
    // Don't stall when result_ready is set - this allows CPU to proceed after uncached access
    wire proc_stall = (state == S_IDLE && i_proc_cen && !cache_hit && !i_proc_finish && !result_ready) ||
                      (state == S_WRITEBACK) ||
                      (state == S_ALLOCATE) ||
                      (state == S_FLUSH) ||
                      (state == S_FLUSH_WB) ||
                      (state == S_UNCACHED) ||
                      (state == S_DONE);

    // ======================================
    // Read data output (combinational for hits)
    // ======================================
    reg [BIT_W-1:0] proc_rdata_reg;
    wire [BIT_W-1:0] hit_rdata = 
        (addr_boff == 2'd0) ? data[addr_idx][31:0] :
        (addr_boff == 2'd1) ? data[addr_idx][63:32] :
        (addr_boff == 2'd2) ? data[addr_idx][95:64] :
                              data[addr_idx][127:96];
    
    // For hit reads in IDLE, return data combinationally; otherwise use registered value
    assign o_proc_rdata = (state == S_IDLE && i_proc_cen && !i_proc_wen && cache_hit) ? hit_rdata : proc_rdata_reg;
    assign o_proc_stall = proc_stall;
    
    // ======================================
    // Memory interface registers
    // ======================================
    reg                cache_finish_reg;
    reg                mem_cen_reg;
    reg                mem_wen_reg;
    reg [ADDR_W-1:0]   mem_addr_reg;
    reg [127:0]        mem_wdata_reg;
    
    assign o_cache_finish = cache_finish_reg;
    assign o_mem_cen      = mem_cen_reg;
    assign o_mem_wen      = mem_wen_reg;
    assign o_mem_addr     = mem_addr_reg;
    assign o_mem_wdata    = mem_wdata_reg;
    
    // Cache available signal - set to 0 during uncached access
    assign o_cache_available = !uncached_mode;

    // ======================================
    // Sequential logic
    // ======================================
    integer i;
    
    always @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            state <= S_IDLE;
            
            for (i = 0; i < NUM_SETS; i = i + 1) begin
                valid[i] <= 0;
                dirty[i] <= 0;
                tag[i]   <= 0;
                data[i]  <= 0;
            end
            
            req_wen    <= 0;
            req_addr   <= 0;
            req_wdata  <= 0;
            flush_cnt  <= 0;
            mem_op_active <= 0;
            uncached_mode <= 0;
            
            proc_rdata_reg   <= 0;
            cache_finish_reg <= 0;
            mem_cen_reg      <= 0;
            mem_wen_reg      <= 0;
            mem_addr_reg     <= 0;
            mem_wdata_reg    <= 0;
            result_ready     <= 0;
        end
        else begin
            case (state)
                // ====================================
                S_IDLE: begin
                    mem_cen_reg <= 0;
                    mem_wen_reg <= 0;
                    mem_op_active <= 0;
                    uncached_mode <= 0;
                    result_ready <= 0;  // Clear result_ready after one cycle
                    
                    if (i_proc_finish) begin
                        // CPU done - start flushing
                        state <= S_FLUSH;
                        flush_cnt <= 0;
                    end
                    else if (i_proc_cen) begin
                        if (cache_hit) begin
                            // Hit - handle immediately
                            if (i_proc_wen) begin
                                // Write hit
                                case (addr_boff)
                                    2'd0: data[addr_idx][31:0]   <= i_proc_wdata;
                                    2'd1: data[addr_idx][63:32]  <= i_proc_wdata;
                                    2'd2: data[addr_idx][95:64]  <= i_proc_wdata;
                                    2'd3: data[addr_idx][127:96] <= i_proc_wdata;
                                endcase
                                dirty[addr_idx] <= 1;
                            end
                            // Read hit - data returned combinationally, no LRU update
                            // Stay in IDLE
                        end
                        else if (block_crosses_boundary) begin
                            // Access to first partial block - do uncached access
                            req_wen   <= i_proc_wen;
                            req_addr  <= i_proc_addr;
                            req_wdata <= i_proc_wdata;
                            
                            state <= S_UNCACHED;
                            uncached_mode <= 1;
                            mem_cen_reg <= 1;
                            mem_wen_reg <= i_proc_wen;
                            mem_addr_reg <= i_proc_addr;
                            mem_wdata_reg <= {96'b0, i_proc_wdata};
                            mem_op_active <= 0;
                        end
                        else begin
                            // Miss - save request and handle
                            req_wen   <= i_proc_wen;
                            req_addr  <= i_proc_addr;
                            req_wdata <= i_proc_wdata;
                            
                            // Check if writeback needed (single line, no victim selection)
                            if (valid[addr_idx] && dirty[addr_idx]) begin
                                state <= S_WRITEBACK;
                                mem_cen_reg <= 1;
                                mem_wen_reg <= 1;
                                mem_addr_reg <= {tag[addr_idx], addr_idx, 4'b0000};
                                mem_wdata_reg <= data[addr_idx];
                                mem_op_active <= 0;
                            end
                            else begin
                                state <= S_ALLOCATE;
                                mem_cen_reg <= 1;
                                mem_wen_reg <= 0;
                                mem_addr_reg <= {i_proc_addr[31:4], 4'b0000};
                                mem_op_active <= 0;
                            end
                        end
                    end
                end
                
                // ====================================
                S_UNCACHED: begin
                    // Handle uncached memory access (single word)
                    if (!mem_op_active) begin
                        mem_op_active <= 1;
                    end
                    else begin
                        mem_cen_reg <= 0;
                        
                        if (!i_mem_stall) begin
                            // Access done
                            if (!req_wen) begin
                                // Read - get data from memory
                                proc_rdata_reg <= i_mem_rdata[31:0];
                            end
                            uncached_mode <= 0;
                            result_ready <= 1;  // Signal that result is ready, don't stall next cycle
                            state <= S_IDLE;
                        end
                    end
                end
                
                // ====================================
                S_WRITEBACK: begin
                    if (!mem_op_active) begin
                        // First cycle - memory will latch request
                        mem_op_active <= 1;
                    end
                    else begin
                        // Subsequent cycles - can deassert cen
                        mem_cen_reg <= 0;
                        
                        if (!i_mem_stall) begin
                            // Writeback done, now allocate
                            state <= S_ALLOCATE;
                            mem_cen_reg <= 1;
                            mem_wen_reg <= 0;
                            mem_addr_reg <= {req_addr[31:4], 4'b0000};
                            mem_op_active <= 0;
                        end
                    end
                end
                
                // ====================================
                S_ALLOCATE: begin
                    if (!mem_op_active) begin
                        mem_op_active <= 1;
                    end
                    else begin
                        mem_cen_reg <= 0;
                        
                        if (!i_mem_stall) begin
                            // Read done, update cache (single line)
                            valid[req_addr[6:4]] <= 1;
                            tag[req_addr[6:4]]   <= req_addr[31:7];
                            
                            if (req_wen) begin
                                dirty[req_addr[6:4]] <= 1;
                                case (req_addr[3:2])
                                    2'd0: data[req_addr[6:4]] <= {i_mem_rdata[127:32], req_wdata};
                                    2'd1: data[req_addr[6:4]] <= {i_mem_rdata[127:64], req_wdata, i_mem_rdata[31:0]};
                                    2'd2: data[req_addr[6:4]] <= {i_mem_rdata[127:96], req_wdata, i_mem_rdata[63:0]};
                                    2'd3: data[req_addr[6:4]] <= {req_wdata, i_mem_rdata[95:0]};
                                endcase
                            end
                            else begin
                                dirty[req_addr[6:4]] <= 0;
                                data[req_addr[6:4]]  <= i_mem_rdata;
                                case (req_addr[3:2])
                                    2'd0: proc_rdata_reg <= i_mem_rdata[31:0];
                                    2'd1: proc_rdata_reg <= i_mem_rdata[63:32];
                                    2'd2: proc_rdata_reg <= i_mem_rdata[95:64];
                                    2'd3: proc_rdata_reg <= i_mem_rdata[127:96];
                                endcase
                            end
                            
                            state <= S_IDLE;
                        end
                    end
                end
                
                // ====================================
                S_FLUSH: begin
                    mem_cen_reg <= 0;
                    
                    if (flush_cnt < 8) begin
                        if (valid[flush_cnt[2:0]] && dirty[flush_cnt[2:0]]) begin
                            state <= S_FLUSH_WB;
                            mem_cen_reg <= 1;
                            mem_wen_reg <= 1;
                            mem_addr_reg <= {tag[flush_cnt[2:0]], flush_cnt[2:0], 4'b0000};
                            mem_wdata_reg <= data[flush_cnt[2:0]];
                            mem_op_active <= 0;
                        end
                        else begin
                            flush_cnt <= flush_cnt + 1;
                        end
                    end
                    else begin
                        state <= S_DONE;
                        cache_finish_reg <= 1;
                    end
                end
                
                // ====================================
                S_FLUSH_WB: begin
                    if (!mem_op_active) begin
                        mem_op_active <= 1;
                    end
                    else begin
                        mem_cen_reg <= 0;
                        
                        if (!i_mem_stall) begin
                            dirty[flush_cnt[2:0]] <= 0;
                            flush_cnt <= flush_cnt + 1;
                            state <= S_FLUSH;
                        end
                    end
                end
                
                // ====================================
                S_DONE: begin
                    // Stay in done state
                    cache_finish_reg <= 1;
                end
                
                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
