# Lab3 Complete Design Guide: Direct-Mapped Cache for Single-Cycle RISC-V CPU

## Table of Contents
1. [Cache Configuration](#1-cache-configuration)
2. [cache.v Code Architecture](#2-cachev-code-architecture)
3. [CHIP.v Code Architecture](#3-chipv-code-architecture)
4. [cache.v Line-by-Line Explanation](#4-cachev-line-by-line-explanation)
5. [CHIP.v Line-by-Line Explanation](#5-chipv-line-by-line-explanation)
6. [Lab3 Folder Structure](#6-lab3-folder-structure)

---

## 1. Cache Configuration

### Cache Specifications

**Type:** Direct-Mapped Write-Back Cache
- **Total Lines:** 8 cache lines
- **Associativity:** 1-way (direct-mapped)
- **Sets:** 8 sets (each set contains exactly 1 line)
- **Block Size:** 128 bits (16 bytes) = 4 words × 32 bits
- **Write Policy:** Write-back with write-allocate
- **Replacement Policy:** None (direct-mapped has no choice)

### Memory Address Format (32 bits)

```
┌─────────────────────────────┬──────────┬─────────────┬────────────┐
│         Tag (25 bits)       │  Index   │ Block Offset│ Byte Offset│
│         [31:7]              │  [6:4]   │    [3:2]    │   [1:0]    │
└─────────────────────────────┴──────────┴─────────────┴────────────┘
                                 3 bits      2 bits        2 bits
```

**Field Breakdown:**
- **Tag [31:7]:** 25 bits - Identifies which block is stored
- **Index [6:4]:** 3 bits - Selects one of 8 sets (2³ = 8)
- **Block Offset [3:2]:** 2 bits - Selects one of 4 words within block
- **Byte Offset [1:0]:** 2 bits - Selects byte within word (ignored for word-aligned access)

### Cache Parameters

```verilog
localparam NUM_SETS = 8;      // 8 cache lines
localparam TAG_W = 25;        // Tag width
localparam INDEX_W = 3;       // Index width (log₂(8) = 3)
localparam BOFF_W = 2;        // Block offset width (log₂(4) = 2)
```

### Total Storage

- **Data:** 8 sets × 128 bits = 1024 bits = 128 bytes
- **Tags:** 8 sets × 25 bits = 200 bits
- **Valid bits:** 8 × 1 = 8 bits
- **Dirty bits:** 8 × 1 = 8 bits
- **Total:** ~1.2 Kbits + control logic
- **Synthesized Area:** 17,301 mm²

### Performance Characteristics

| Test Case | Cycles | Status |
|-----------|--------|--------|
| I1 (Factorial) | 425 | PASS ✅ |
| I2 (HW1) | 477 | PASS ✅ |
| I3 (Insertion Sort) | 618 | PASS ✅ |
| I4 (Bubble Sort) | 708 | PASS ✅ |

---

## 2. cache.v Code Architecture

### Module Interface

```verilog
module Cache#(
    parameter BIT_W = 32,
    parameter ADDR_W = 32
)(
    input i_clk,
    input i_rst_n,
    // Processor interface (to CPU)
    input i_proc_cen,              // CPU requests access
    input i_proc_wen,              // Write enable
    input [31:0] i_proc_addr,      // CPU address
    input [31:0] i_proc_wdata,     // CPU write data
    output [31:0] o_proc_rdata,    // Data to CPU
    output o_proc_stall,           // Stall CPU on miss
    input i_proc_finish,           // CPU done, start flush
    output o_cache_finish,         // Cache flush complete
    // Memory interface (to memory.v)
    output o_mem_cen,              // Memory enable
    output o_mem_wen,              // Memory write enable
    output [31:0] o_mem_addr,      // Memory address
    output [127:0] o_mem_wdata,    // 128-bit block write
    input [127:0] i_mem_rdata,     // 128-bit block read
    input i_mem_stall,             // Memory busy
    output o_cache_available,      // Cache available (not uncached)
    // Others
    input [31:0] i_offset          // Memory offset (for boundary check)
);
```

### Major Components

#### 1. Storage Arrays
```verilog
reg               valid   [0:NUM_SETS-1];  // 8 valid bits
reg               dirty   [0:NUM_SETS-1];  // 8 dirty bits  
reg [TAG_W-1:0]   tag     [0:NUM_SETS-1];  // 8 tags (25 bits each)
reg [127:0]       data    [0:NUM_SETS-1];  // 8 data blocks (128 bits)
```

#### 2. FSM States
```verilog
S_IDLE       - Ready for CPU requests, handle hits
S_WRITEBACK  - Writing dirty block to memory
S_ALLOCATE   - Fetching new block from memory
S_FLUSH      - Scanning for dirty blocks to flush
S_FLUSH_WB   - Writing one block during flush
S_DONE       - Flush complete
S_UNCACHED   - Boundary-crossing access (special case)
```

#### 3. Control Logic
- **Hit Detection:** Combinational (tag comparison + valid check)
- **Stall Logic:** Combinational (stall on miss or busy states)
- **Address Decode:** Extracts tag, index, block offset from address
- **Memory Handshake:** Two-cycle protocol with mem_op_active flag

#### 4. Data Paths
- **Read Hit Path:** Combinational (zero-cycle latency)
- **Write Hit Path:** Single-cycle (update cache + mark dirty)
- **Miss Path:** Multi-cycle (writeback → allocate → return to IDLE)

---

## 3. CHIP.v Code Architecture

### Module Interface

```verilog
module CPU #(
    parameter BIT_W = 32
)(
    // Clock
    input i_clk,
    input i_rst_n,
    // Instruction Memory
    input [31:0] i_IMEM_data,      // Instruction from memory
    output [31:0] o_IMEM_addr,     // PC (instruction address)
    output o_IMEM_cen,             // Instruction memory enable
    // Data Memory (via Cache)
    input i_DMEM_stall,            // Cache stall signal
    input [31:0] i_DMEM_rdata,     // Data from cache
    output o_DMEM_cen,             // Cache enable
    output o_DMEM_wen,             // Cache write enable
    output [31:0] o_DMEM_addr,     // Data address
    output [31:0] o_DMEM_wdata,    // Data to write
    // Finish Procedure
    output o_finish,               // Program complete
    // Cache Coordination
    input i_cache_finish,          // Cache flush done
    output o_proc_finish           // CPU signals finish (start flush)
);
```

### Major Components

#### 1. Instruction Decoder
- **Opcode Extraction:** inst[6:0]
- **Register Fields:** rd, rs1, rs2
- **Function Fields:** funct3, funct7
- **Immediate Generation:** I, S, B, U, J formats

#### 2. Register File (Reg_file.v)
- **32 Registers:** x0-x31 (x0 hardwired to 0)
- **Dual Read Ports:** rs1, rs2
- **Single Write Port:** rd
- **Synchronous Write:** Updates on rising edge

#### 3. ALU (Arithmetic Logic Unit)
- **Operations:** ADD, SUB, AND, XOR, MUL, SLLI, SRAI, SLTI
- **Operand Selection:** Register or immediate
- **Result:** 32-bit output

#### 4. Control Unit
- **Instruction Type Detection:** R, I, Load, Store, Branch, JAL, JALR, AUIPC, ECALL
- **Memory Control:** mem_read, mem_write signals
- **Register Write Control:** reg_write signal
- **Write-back Selection:** ALU result, memory data, or PC+4

#### 5. Branch Unit
- **Comparisons:** BEQ, BNE, BLT, BGE
- **Branch Taken:** Computed combinationally
- **Next PC:** PC+4, PC+imm_B, PC+imm_J, or ALU result

#### 6. PC (Program Counter)
- **Reset Value:** 0x00010000
- **Update:** Hold on stall or finish, otherwise use next_PC
- **Synchronous:** Updates on rising edge

---

## 4. cache.v Line-by-Line Explanation

### Module Declaration (Lines 1-25)

```verilog
module Cache#(
    parameter BIT_W = 32,
    parameter ADDR_W = 32
)(
    input i_clk,
    input i_rst_n,
```
- **Parameters:** Word width (32 bits), address width (32 bits)
- **Clock/Reset:** Synchronous design with active-low reset

```verilog
    // processor interface
    input i_proc_cen,
    input i_proc_wen,
    input [ADDR_W-1:0] i_proc_addr,
    input [BIT_W-1:0]  i_proc_wdata,
    output [BIT_W-1:0] o_proc_rdata,
    output o_proc_stall,
    input i_proc_finish,
    output o_cache_finish,
```
- **Processor Interface:**
  - `i_proc_cen`: CPU requests cache access
  - `i_proc_wen`: 1=write, 0=read
  - `i_proc_addr`: Physical address from CPU
  - `i_proc_wdata`: Data to write
  - `o_proc_rdata`: Data to CPU
  - `o_proc_stall`: Tell CPU to wait (miss/busy)
  - `i_proc_finish`: CPU done, start flushing dirty blocks
  - `o_cache_finish`: Cache flush complete

```verilog
    // memory interface
    output o_mem_cen,
    output o_mem_wen,
    output [ADDR_W-1:0] o_mem_addr,
    output [BIT_W*4-1:0]  o_mem_wdata,
    input [BIT_W*4-1:0] i_mem_rdata,
    input i_mem_stall,
    output o_cache_available,
```
- **Memory Interface:**
  - `o_mem_cen/wen`: Memory enable and write enable
  - `o_mem_addr`: Block-aligned address (bits [3:0] = 0)
  - `o_mem_wdata`: 128-bit block to write
  - `i_mem_rdata`: 128-bit block from memory
  - `i_mem_stall`: Memory busy (10-cycle latency)
  - `o_cache_available`: 0 during uncached access

```verilog
    // others
    input  [ADDR_W-1: 0] i_offset
);
```
- **i_offset:** Memory start address (for boundary detection)

### Cache Configuration (Lines 27-34)

```verilog
localparam NUM_SETS = 8;
localparam TAG_W = 25;
localparam INDEX_W = 3;
localparam BOFF_W = 2;
```
- **NUM_SETS = 8:** 8 cache lines (direct-mapped)
- **TAG_W = 25:** Tag width (32 - 3 - 2 - 2 = 25 bits)
- **INDEX_W = 3:** Index width (log₂(8) = 3 bits)
- **BOFF_W = 2:** Block offset (log₂(4) = 2 bits for 4 words)

### FSM States (Lines 36-47)

```verilog
localparam S_IDLE       = 3'd0;
localparam S_WRITEBACK  = 3'd1;
localparam S_ALLOCATE   = 3'd2;
localparam S_FLUSH      = 3'd3;
localparam S_FLUSH_WB   = 3'd4;
localparam S_DONE       = 3'd5;
localparam S_UNCACHED   = 3'd6;

reg [2:0] state;
```
- **S_IDLE:** Ready for CPU requests
- **S_WRITEBACK:** Evicting dirty block to memory
- **S_ALLOCATE:** Fetching new block from memory
- **S_FLUSH:** Scanning all sets for dirty blocks
- **S_FLUSH_WB:** Writing one dirty block during flush
- **S_DONE:** Flush complete, wait for system to finish
- **S_UNCACHED:** Handle boundary-crossing access

### Cache Storage Arrays (Lines 49-56)

```verilog
reg               valid   [0:NUM_SETS-1];
reg               dirty   [0:NUM_SETS-1];
reg [TAG_W-1:0]   tag     [0:NUM_SETS-1];
reg [127:0]       data    [0:NUM_SETS-1];
```
- **valid[i]:** 1=line contains valid data, 0=empty
- **dirty[i]:** 1=modified (needs writeback), 0=clean
- **tag[i]:** 25-bit tag for line i
- **data[i]:** 128-bit data block (4 words)

### Saved Request Registers (Lines 58-62)

```verilog
reg               req_wen;
reg [ADDR_W-1:0]  req_addr;
reg [BIT_W-1:0]   req_wdata;
```
- **Purpose:** Save CPU request during miss handling
- **Why:** CPU may change address while cache fetches from memory
- **Usage:** Used in S_ALLOCATE to complete the original request

### Control Flags (Lines 64-67)

```verilog
reg [3:0] flush_cnt;
reg mem_op_active;
reg uncached_mode;
reg result_ready;
```
- **flush_cnt:** Counter for flush (0-7 for 8 sets)
- **mem_op_active:** Memory handshake flag (2-cycle protocol)
- **uncached_mode:** Flag for uncached access (disables cache)
- **result_ready:** Prevents stall loop after uncached access

### Boundary Detection (Lines 69-76)

```verilog
wire [ADDR_W-1:0] block_aligned_addr = {i_proc_addr[31:4], 4'b0000};
wire block_crosses_boundary = (block_aligned_addr < i_offset);
```
- **block_aligned_addr:** Address aligned to 128-bit block boundary
- **block_crosses_boundary:** 1 if block starts before i_offset
- **Purpose:** Detect when caching would read invalid memory
- **Example:** If i_offset=0x10000000 and addr=0x0FFFFFFC, block would start at 0x0FFFFFF0 (before valid memory)

### Address Decode (Lines 78-84)

```verilog
wire [ADDR_W-1:0] check_addr = (state == S_IDLE) ? i_proc_addr : req_addr;
wire [TAG_W-1:0]   addr_tag  = check_addr[31:7];
wire [INDEX_W-1:0] addr_idx  = check_addr[6:4];
wire [BOFF_W-1:0]  addr_boff = check_addr[3:2];
```
- **check_addr:** Use live CPU address in IDLE, saved address in other states
- **addr_tag:** Extract tag bits [31:7]
- **addr_idx:** Extract index bits [6:4] (selects set 0-7)
- **addr_boff:** Extract block offset [3:2] (selects word 0-3)

### Hit Detection (Lines 86-88)

```verilog
wire cache_hit = valid[addr_idx] && (tag[addr_idx] == addr_tag);
```
- **Combinational:** Hit detection happens immediately
- **Conditions:** (1) Valid bit set, (2) Tag matches
- **Direct-mapped:** Only one tag to compare per index

### Stall Logic (Lines 90-97)

```verilog
wire proc_stall = (state == S_IDLE && i_proc_cen && !cache_hit && 
                   !i_proc_finish && !result_ready) ||
                  (state == S_WRITEBACK) ||
                  (state == S_ALLOCATE) ||
                  (state == S_FLUSH) ||
                  (state == S_FLUSH_WB) ||
                  (state == S_UNCACHED) ||
                  (state == S_DONE);
```
- **Stall CPU when:**
  - IDLE + miss (need to fetch)
  - Any busy state (cache servicing request)
- **Don't stall when:**
  - Cache hit (serve immediately)
  - i_proc_finish (start flush without delay)
  - result_ready (uncached access just completed)

### Read Data Mux (Lines 99-110)

```verilog
reg [BIT_W-1:0] proc_rdata_reg;
wire [BIT_W-1:0] hit_rdata = 
    (addr_boff == 2'd0) ? data[addr_idx][31:0] :
    (addr_boff == 2'd1) ? data[addr_idx][63:32] :
    (addr_boff == 2'd2) ? data[addr_idx][95:64] :
                          data[addr_idx][127:96];

assign o_proc_rdata = (state == S_IDLE && i_proc_cen && !i_proc_wen && cache_hit) 
                      ? hit_rdata : proc_rdata_reg;
```
- **hit_rdata:** Combinational mux selects word from block
- **o_proc_rdata:** Returns hit_rdata on hit, proc_rdata_reg on miss
- **Zero-cycle hits:** Data available immediately

### Memory Interface Registers (Lines 112-123)

```verilog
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
assign o_cache_available = !uncached_mode;
```
- **All outputs registered:** Clean timing, hold values during memory access
- **mem_addr_reg:** Physical address (memory.v subtracts i_offset internally)

### Reset Logic (Lines 125-159)

```verilog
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
```
- **Invalidate all lines:** Set valid[i] = 0 for all sets
- **Clear all registers:** Initialize to known state
- **Cold start:** Cache starts empty

### S_IDLE State (Lines 161-237)

**Case 1: CPU Finish Signal (Lines 175-178)**
```verilog
if (i_proc_finish) begin
    state <= S_FLUSH;
    flush_cnt <= 0;
end
```
- **Trigger:** CPU signals program done (ECALL executed)
- **Action:** Start flushing all dirty blocks to memory

**Case 2: Cache Hit + Write (Lines 183-192)**
```verilog
if (cache_hit && i_proc_wen) begin
    case (addr_boff)
        2'd0: data[addr_idx][31:0]   <= i_proc_wdata;
        2'd1: data[addr_idx][63:32]  <= i_proc_wdata;
        2'd2: data[addr_idx][95:64]  <= i_proc_wdata;
        2'd3: data[addr_idx][127:96] <= i_proc_wdata;
    endcase
    dirty[addr_idx] <= 1;
end
```
- **Write-back policy:** Update cache only, mark dirty
- **Merge write:** Update one word within 128-bit block
- **Stay in IDLE:** Single-cycle operation

**Case 3: Cache Hit + Read (Lines 194)**
```verilog
// Read hit - data returned combinationally
// Stay in IDLE
```
- **Combinational read:** Data available via hit_rdata
- **Zero-cycle latency:** No stall needed

**Case 4: Boundary Crossing (Lines 196-205)**
```verilog
else if (block_crosses_boundary) begin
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
```
- **Special case:** Block would cross memory boundary
- **Solution:** Do uncached single-word access
- **Bypass cache:** Access memory directly

**Case 5: Cache Miss (Lines 207-225)**
```verilog
else begin
    req_wen   <= i_proc_wen;
    req_addr  <= i_proc_addr;
    req_wdata <= i_proc_wdata;
    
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
```
- **Save request:** Will complete after block fetch
- **Check dirty:** Current line needs writeback?
- **Dirty:** S_WRITEBACK → S_ALLOCATE
- **Clean:** S_ALLOCATE directly

### S_UNCACHED State (Lines 239-256)

```verilog
S_UNCACHED: begin
    if (!mem_op_active) begin
        mem_op_active <= 1;
    end
    else begin
        mem_cen_reg <= 0;
        
        if (!i_mem_stall) begin
            if (!req_wen) begin
                proc_rdata_reg <= i_mem_rdata[31:0];
            end
            uncached_mode <= 0;
            result_ready <= 1;
            state <= S_IDLE;
        end
    end
end
```
- **Two-cycle handshake:** Set mem_op_active, then wait
- **Wait for !i_mem_stall:** Memory operation complete
- **Save read data:** Store in proc_rdata_reg
- **Set result_ready:** Prevents stall on return to IDLE

### S_WRITEBACK State (Lines 258-276)

```verilog
S_WRITEBACK: begin
    if (!mem_op_active) begin
        mem_op_active <= 1;
    end
    else begin
        mem_cen_reg <= 0;
        
        if (!i_mem_stall) begin
            state <= S_ALLOCATE;
            mem_cen_reg <= 1;
            mem_wen_reg <= 0;
            mem_addr_reg <= {req_addr[31:4], 4'b0000};
            mem_op_active <= 0;
        end
    end
end
```
- **Write dirty block:** Send to memory
- **Two-cycle handshake:** Same as uncached
- **After writeback:** Proceed to S_ALLOCATE
- **Prepare allocate:** Set up read request for new block

### S_ALLOCATE State (Lines 278-317)

```verilog
S_ALLOCATE: begin
    if (!mem_op_active) begin
        mem_op_active <= 1;
    end
    else begin
        mem_cen_reg <= 0;
        
        if (!i_mem_stall) begin
            valid[req_addr[6:4]] <= 1;
            tag[req_addr[6:4]]   <= req_addr[31:7];
            
            if (req_wen) begin
                dirty[req_addr[6:4]] <= 1;
                case (req_addr[3:2])
                    2'd0: data[...] <= {i_mem_rdata[127:32], req_wdata};
                    2'd1: data[...] <= {i_mem_rdata[127:64], req_wdata, ...};
                    2'd2: data[...] <= {i_mem_rdata[127:96], req_wdata, ...};
                    2'd3: data[...] <= {req_wdata, i_mem_rdata[95:0]};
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
```
- **Receive block:** 128-bit data from memory
- **Update cache:** valid=1, new tag, new data
- **Write miss:** Merge CPU write with fetched data, mark dirty
- **Read miss:** Save block, extract word to proc_rdata_reg
- **Return to IDLE:** CPU can proceed next cycle

### S_FLUSH State (Lines 319-339)

```verilog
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
```
- **Scan all sets:** flush_cnt from 0 to 7
- **Check dirty:** If valid AND dirty, writeback
- **Skip clean:** Increment counter
- **All done:** Go to S_DONE, assert cache_finish

### S_FLUSH_WB State (Lines 341-355)

```verilog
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
```
- **Write one block:** Writeback during flush
- **Clear dirty bit:** Block now clean
- **Increment counter:** Move to next set
- **Return to S_FLUSH:** Continue scanning

### S_DONE State (Lines 357-360)

```verilog
S_DONE: begin
    cache_finish_reg <= 1;
end
```
- **Terminal state:** Hold finish signal high
- **Wait for system:** CPU checks i_cache_finish before final o_finish

---

## 5. CHIP.v Line-by-Line Explanation

### Module Declaration (Lines 1-25)

```verilog
module CPU #(
    parameter BIT_W = 32
)(
    // clock
    input               i_clk,
    input               i_rst_n,
```
- **Single-cycle CPU:** Executes one instruction per cycle (when not stalled)
- **Active-low reset:** System initializes on reset

```verilog
    // instruction memory
    input  [BIT_W-1:0]  i_IMEM_data,
    output [BIT_W-1:0]  o_IMEM_addr,
    output              o_IMEM_cen,
```
- **Instruction fetch:** PC → instruction memory → instruction
- **o_IMEM_addr = PC:** Program counter is instruction address
- **o_IMEM_cen = 1:** Always fetching (single-cycle)

```verilog
    // data memory
    input               i_DMEM_stall,
    input  [BIT_W-1:0]  i_DMEM_rdata,
    output              o_DMEM_cen,
    output              o_DMEM_wen,
    output [BIT_W-1:0]  o_DMEM_addr,
    output [BIT_W-1:0]  o_DMEM_wdata,
```
- **Data memory interface:** Actually connected to cache
- **i_DMEM_stall:** Cache miss causes stall
- **o_DMEM_cen:** Enable on load/store
- **o_DMEM_wen:** 1=store, 0=load
- **o_DMEM_addr:** Address from ALU
- **o_DMEM_wdata:** Data from rs2

```verilog
    // finnish procedure
    output              o_finish,
    // cache
    input               i_cache_finish,
    output              o_proc_finish
);
```
- **o_proc_finish:** CPU signals ECALL (start cache flush)
- **i_cache_finish:** Cache flush complete
- **o_finish:** Final finish (proc_finish AND cache_finish)

### RISC-V Instruction Formats (Lines 27-66)

**Opcodes (Lines 29-38)**
```verilog
localparam OP_R_TYPE    = 7'b0110011;  // ADD, SUB, AND, XOR, MUL
localparam OP_I_TYPE    = 7'b0010011;  // ADDI, SLLI, SLTI, SRAI
localparam OP_LOAD      = 7'b0000011;  // LW
localparam OP_STORE     = 7'b0100011;  // SW
localparam OP_BRANCH    = 7'b1100011;  // BEQ, BNE, BLT, BGE
localparam OP_JAL       = 7'b1101111;  // JAL
localparam OP_JALR      = 7'b1100111;  // JALR
localparam OP_AUIPC     = 7'b0010111;  // AUIPC
localparam OP_ECALL     = 7'b1110011;  // ECALL (finish)
```

**Function Codes (Lines 40-62)**
```verilog
localparam F3_ADD_SUB   = 3'b000;
localparam F3_AND       = 3'b111;
localparam F3_XOR       = 3'b100;
// ... etc
```
- **funct3:** Distinguishes operations within same opcode
- **funct7:** Further distinguishes (e.g., ADD vs SUB)

### Instruction Decode (Lines 68-91)

```verilog
wire [31:0] inst;
assign inst = i_IMEM_data;

wire [6:0]  opcode;
wire [4:0]  rd, rs1, rs2;
wire [2:0]  funct3;
wire [6:0]  funct7;

assign opcode = inst[6:0];
assign rd     = inst[11:7];
assign funct3 = inst[14:12];
assign rs1    = inst[19:15];
assign rs2    = inst[24:20];
assign funct7 = inst[31:25];
```
- **Extract fields:** Split 32-bit instruction into components

**Immediate Generation (Lines 80-85)**
```verilog
assign imm_I = {{20{inst[31]}}, inst[31:20]};
assign imm_S = {{20{inst[31]}}, inst[31:25], inst[11:7]};
assign imm_B = {{19{inst[31]}}, inst[31], inst[7], inst[30:25], inst[11:8], 1'b0};
assign imm_U = {inst[31:12], 12'b0};
assign imm_J = {{11{inst[31]}}, inst[31], inst[19:12], inst[20], inst[30:21], 1'b0};
```
- **Sign extension:** Replicate sign bit to fill 32 bits
- **Different formats:** I, S, B, U, J each have different bit layouts

### Register File (Lines 87-106)

```verilog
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
```
- **32 registers:** x0-x31 (x0 always 0)
- **Read ports:** rs1, rs2 (combinational)
- **Write port:** rd (synchronous, gated by wen)

### Control Signals (Lines 108-136)

```verilog
reg is_R_type, is_I_type, is_load, is_store, is_branch, 
    is_jal, is_jalr, is_auipc, is_ecall;
reg mem_read, mem_write;
reg reg_write;
reg [1:0] wb_sel;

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
    
    reg_write = is_R_type | is_I_type | is_load | is_jal | is_jalr | is_auipc;
    
    if (is_load)
        wb_sel = 2'd1;  // Memory data
    else if (is_jal | is_jalr)
        wb_sel = 2'd2;  // PC + 4
    else
        wb_sel = 2'd0;  // ALU result
end
```
- **Instruction type:** Decode opcode to determine operation
- **Memory control:** Enable read/write for loads/stores
- **Register write:** Most instructions write to rd
- **Write-back source:** ALU, memory, or PC+4

### ALU Operand Selection (Lines 138-159)

```verilog
reg [31:0] alu_op1, alu_op2;

always @(*) begin
    if (is_auipc)
        alu_op1 = PC;
    else
        alu_op1 = reg_rdata1;
    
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
```
- **alu_op1:** PC for AUIPC, otherwise rs1
- **alu_op2:** Register (R-type) or immediate (I/S/U)

### ALU Operation (Lines 161-206)

```verilog
wire signed [31:0] signed_op1, signed_op2;
assign signed_op1 = alu_op1;
assign signed_op2 = alu_op2;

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
                    alu_result = alu_op1 >> alu_op2[4:0];
            end
        endcase
    end
    else if (is_load | is_store | is_jalr | is_auipc) begin
        alu_result = alu_op1 + alu_op2;
    end
end
```
- **R-type:** ADD, SUB, MUL, AND, XOR based on funct3/funct7
- **I-type:** ADDI, SLLI, SLTI, SRAI based on funct3
- **Address calculation:** Load/store/JALR/AUIPC use addition

### Branch Logic (Lines 208-222)

```verilog
reg branch_taken;

always @(*) begin
    branch_taken = 1'b0;
    
    if (is_branch) begin
        case (funct3)
            F3_BEQ: branch_taken = (reg_rdata1 == reg_rdata2);
            F3_BNE: branch_taken = (reg_rdata1 != reg_rdata2);
            F3_BLT: branch_taken = ($signed(reg_rdata1) < $signed(reg_rdata2));
            F3_BGE: branch_taken = ($signed(reg_rdata1) >= $signed(reg_rdata2));
        endcase
    end
end
```
- **Compare rs1 and rs2:** Equality, less than, greater/equal
- **Signed comparison:** Use $signed() for BLT/BGE

### Next PC Logic (Lines 224-235)

```verilog
reg [31:0] next_PC;

always @(*) begin
    if (is_jal)
        next_PC = PC + imm_J;
    else if (is_jalr)
        next_PC = (alu_result) & ~32'd1;
    else if (is_branch && branch_taken)
        next_PC = PC + imm_B;
    else
        next_PC = PC + 32'd4;
end
```
- **JAL:** PC + immediate (unconditional jump)
- **JALR:** ALU result (rs1 + imm) with LSB cleared
- **Branch:** PC + imm_B if taken
- **Default:** PC + 4 (next instruction)

### Write-back Data Selection (Lines 237-246)

```verilog
reg [31:0] wb_data;

always @(*) begin
    case (wb_sel)
        2'd0: wb_data = alu_result;
        2'd1: wb_data = i_DMEM_rdata;
        2'd2: wb_data = PC + 32'd4;
        default: wb_data = alu_result;
    endcase
end
```
- **wb_sel=0:** ALU result (R-type, I-type, AUIPC)
- **wb_sel=1:** Memory data (LW)
- **wb_sel=2:** PC+4 (JAL, JALR for return address)

### Finish Signal Logic (Lines 248-257)

```verilog
reg finish_reg;
reg finish_reg_nxt;

always @(*) begin
    finish_reg_nxt = finish_reg;
    
    if (is_ecall && !i_DMEM_stall)
        finish_reg_nxt = 1'b1;
end
```
- **ECALL:** System call to finish program
- **Check stall:** Only finish when cache not busy
- **Latch:** Once set, stays set

### Register File Write Enable (Lines 259-263)

```verilog
assign reg_wen = reg_write && !i_DMEM_stall && !finish_reg && (rd != 5'd0);
assign reg_wdata = wb_data;
```
- **Conditions to write:**
  1. Instruction writes register (reg_write)
  2. Not stalled (cache ready)
  3. Not finished (ECALL not executed)
  4. rd ≠ 0 (x0 always 0, can't write)

### Memory Interface (Lines 265-270)

```verilog
assign o_DMEM_cen   = (mem_read | mem_write) && !finish_reg;
assign o_DMEM_wen   = mem_write && !finish_reg;
assign o_DMEM_addr  = alu_result;
assign o_DMEM_wdata = reg_rdata2;
```
- **o_DMEM_cen:** Enable on load/store (not after finish)
- **o_DMEM_wen:** 1 for stores, 0 for loads
- **o_DMEM_addr:** ALU computes effective address
- **o_DMEM_wdata:** rs2 contains data to store

### Instruction Memory Interface (Lines 272-275)

```verilog
assign o_IMEM_addr = PC;
assign o_IMEM_cen  = 1'b1;
```
- **Always fetch:** Single-cycle CPU always reads instruction
- **PC is address:** Program counter points to current instruction

### Finish Signals (Lines 277-280)

```verilog
assign o_finish      = finish_reg && i_cache_finish;
assign o_proc_finish = finish_reg;
```
- **o_proc_finish:** CPU done (triggers cache flush)
- **o_finish:** System done (CPU + cache both finished)

### PC Register (Lines 282-294)

```verilog
reg [BIT_W-1:0] PC;

always @(posedge i_clk or negedge i_rst_n) begin
    if (!i_rst_n) begin
        PC <= 32'h00010000;
        finish_reg <= 1'b0;
    end
    else begin
        finish_reg <= finish_reg_nxt;
        
        if (!i_DMEM_stall && !finish_reg)
            PC <= next_PC;
    end
end
```
- **Reset PC:** 0x00010000 (instruction memory start)
- **Update PC:** Only when not stalled and not finished
- **Hold PC:** On cache miss or after ECALL

---

## 6. Lab3 Folder Structure

### Directory Layout

```
Lab3/
├── code/
│   ├── src/
│   │   ├── cache.v          # Direct-mapped cache implementation
│   │   └── CHIP.v           # Single-cycle RISC-V CPU
│   ├── supplied/
│   │   ├── memory.v         # Main memory module (10-cycle latency)
│   │   └── Regfile.v        # 32-register file
│   ├── tb/
│   │   └── tb.v             # Testbench (connects CPU, cache, memory)
│   ├── Pattern/
│   │   ├── I1/              # Test 1: Factorial
│   │   │   ├── mem_I.dat    # Instruction memory
│   │   │   ├── mem_D.dat    # Data memory initial values
│   │   │   └── golden.dat   # Expected final memory
│   │   ├── I2/              # Test 2: HW1
│   │   ├── I3/              # Test 3: Insertion sort
│   │   └── I4/              # Test 4: Bubble sort
│   └── Gen_Pattern/
│       ├── I1_fact_gen.py   # Generate factorial test
│       ├── I2_hw1_gen.py    # Generate HW1 test
│       ├── I3_insertion_sort_gen.py
│       └── I4_bubble_sort_gen.py
├── log/
│   ├── output_1.txt         # I1 simulation results
│   ├── output_2.txt         # I2 simulation results
│   ├── output_3.txt         # I3 simulation results
│   ├── output_4.txt         # I4 simulation results
│   ├── synth_cpu.log        # CPU synthesis log
│   └── synth_cache.log      # Cache synthesis log
├── Makefile                 # Build and test automation
├── docker-compose.yml       # Docker container config
├── parse.py                 # Extract area and latch info
├── run_all.sh               # Run all tests
├── test_cache_sizes.sh      # Test different cache sizes
├── create_graphs.py         # Generate analysis graphs
├── graph1_size_vs_cycles.csv
├── graph2_size_vs_area.csv
├── REPORT_DATA.txt          # Collected analysis data
├── README_REPORT.md         # Report writing guide
└── Cache_Design_Guide_direct_mapped.md  # This file
```

### File Interactions

#### Simulation Flow

```
┌─────────────────────────────────────────────────────────────────┐
│  tb.v (Testbench)                                               │
│                                                                 │
│  1. Load mem_I.dat → Instruction Memory                        │
│  2. Load mem_D.dat → Data Memory                               │
│  3. Initialize signals, start clock                            │
│                                                                 │
│  ┌──────────────┐        ┌──────────────┐        ┌──────────┐│
│  │   CHIP.v     │───────→│   cache.v    │───────→│ memory.v ││
│  │    (CPU)     │←───────│   (Cache)    │←───────│ (Memory) ││
│  └──────────────┘        └──────────────┘        └──────────┘│
│         │                       │                      │       │
│         │ i_IMEM_data          │ i_mem_rdata          │       │
│         │ (instruction)        │ (128-bit block)      │       │
│         ↓                       ↓                      ↓       │
│  ┌──────────────────────────────────────────────────────────┐ │
│  │ Control: Check PC, count cycles, verify golden.dat      │ │
│  └──────────────────────────────────────────────────────────┘ │
│                                                                 │
│  4. Wait for o_finish (CPU + Cache done)                       │
│  5. Compare final memory with golden.dat                       │
│  6. Print PASS/FAIL and cycle count                            │
└─────────────────────────────────────────────────────────────────┘
```

#### CPU ↔ Cache Interface

**CPU Sends to Cache:**
```verilog
o_DMEM_cen   → i_proc_cen      // Enable cache
o_DMEM_wen   → i_proc_wen      // Write enable
o_DMEM_addr  → i_proc_addr     // Address (from ALU)
o_DMEM_wdata → i_proc_wdata    // Data to write (from rs2)
o_proc_finish → i_proc_finish  // Signal ECALL (start flush)
```

**Cache Sends to CPU:**
```verilog
o_proc_rdata → i_DMEM_rdata    // Read data (32 bits)
o_proc_stall → i_DMEM_stall    // Stall on miss/busy
o_cache_finish → i_cache_finish // Flush complete
```

**Stall Behavior:**
1. CPU executes instruction
2. Load/store accesses cache
3. Cache miss: `o_proc_stall = 1`
4. CPU holds PC, doesn't update registers
5. Cache fetches from memory
6. Cache ready: `o_proc_stall = 0`
7. CPU proceeds with instruction

#### Cache ↔ Memory Interface

**Cache Sends to Memory:**
```verilog
o_mem_cen    → i_cen           // Memory enable
o_mem_wen    → i_wen           // 1=write, 0=read
o_mem_addr   → i_addr          // Physical address
o_mem_wdata  → i_wdata         // 128-bit block write
```

**Memory Sends to Cache:**
```verilog
o_rdata      → i_mem_rdata     // 128-bit block read
o_stall      → i_mem_stall     // Busy (10 cycles)
```

**Memory Module Features:**
- **10-cycle latency:** Read/write takes 10 clock cycles
- **128-bit blocks:** Transfers 4 words at once
- **Offset handling:** Subtracts i_offset internally (`addr_true = addr - i_offset`)
- **Two instances:** DMEM (data memory) and SMEM (stack memory)

#### Testbench Coordination

**tb.v Responsibilities:**
1. **Instantiate modules:** CPU, Cache, DMEM, SMEM
2. **Connect signals:** Wire CPU ↔ Cache ↔ Memory
3. **Load test data:** Read .dat files into memory arrays
4. **Clock generation:** 10ns period (100MHz)
5. **Monitor execution:** Count cycles, check finish
6. **Verify results:** Compare final memory with golden
7. **Report:** Print PASS/FAIL and statistics

**Memory Regions:**
```
0x00010000 - Instruction Memory (mem_I.dat)
0x10000000 - Data Memory (mem_D.dat, i_offset for DMEM)
0x7ff00000 - Stack Memory (i_offset for SMEM)
```

#### Build and Test Process

**Makefile Flow:**
```bash
make run
  ├─→ docker compose up
  │   ├─→ Synthesize CPU (yosys)
  │   │   └─→ log/synth_cpu.log
  │   ├─→ Synthesize Cache (yosys)
  │   │   └─→ log/synth_cache.log
  │   ├─→ Run I1 test (iverilog + vvp)
  │   │   └─→ log/output_1.txt
  │   ├─→ Run I2 test
  │   │   └─→ log/output_2.txt
  │   ├─→ Run I3 test
  │   │   └─→ log/output_3.txt
  │   └─→ Run I4 test
  │       └─→ log/output_4.txt
  └─→ Analyze results (parse.py)
      └─→ Print area and latch statistics
```

**Analysis Tools:**
- **parse.py:** Extract area (mm²) and latch count from synthesis logs
- **test_cache_sizes.sh:** Test 1, 2, 4, 8, 16 sets and collect data
- **create_graphs.py:** Generate summary tables for report

### Data Flow Example: Load Instruction

**Step 1: CPU Fetch**
```
CPU.PC = 0x00010040
  → tb.IMEM_addr = 0x00010040
  → tb.IMEM_data = 0x00002283  (lw x5, 0(x0))
```

**Step 2: CPU Decode**
```
opcode = 0000011 (LOAD)
funct3 = 010 (LW)
rd = 5 (x5)
rs1 = 0 (x0)
imm_I = 0
```

**Step 3: CPU Execute**
```
alu_result = reg_rdata1 + imm_I
           = 0 + 0
           = 0x00000000
```

**Step 4: CPU Memory Access**
```
o_DMEM_cen = 1
o_DMEM_wen = 0 (read)
o_DMEM_addr = 0x00000000
```

**Step 5: Cache Lookup**
```
i_proc_addr = 0x00000000
tag = 0x00000000[31:7] = 0x000000
index = 0x00000000[6:4] = 0
block_offset = 0x00000000[3:2] = 0

Check cache[0]:
  valid[0] = 0  → MISS
```

**Step 6: Cache Miss Handling**
```
State: S_IDLE → S_ALLOCATE
mem_addr_reg = 0x00000000 (block-aligned)
mem_cen_reg = 1, mem_wen_reg = 0
o_proc_stall = 1  (stall CPU)
```

**Step 7: Memory Fetch**
```
Memory receives:
  i_addr = 0x00000000
  i_wen = 0 (read)
  
Wait 10 cycles...

Memory returns:
  o_rdata = 128-bit block
  o_stall = 0 (done)
```

**Step 8: Cache Allocate**
```
valid[0] = 1
tag[0] = 0x000000
dirty[0] = 0
data[0] = 128-bit block

Extract word:
  proc_rdata_reg = data[0][31:0]

State: S_ALLOCATE → S_IDLE
o_proc_stall = 0  (resume CPU)
```

**Step 9: CPU Write-back**
```
wb_sel = 1 (memory data)
wb_data = i_DMEM_rdata = proc_rdata_reg
reg_wen = 1
reg_rd = 5
reg_wdata = wb_data

→ x5 = loaded value
```

**Step 10: CPU Update PC**
```
i_DMEM_stall = 0 (cache ready)
next_PC = PC + 4 = 0x00010044
PC = next_PC
```

**Total Cycles for Load Miss:** ~11-12 cycles (1 cycle decode + 10 cycles memory)

### Key Design Principles

1. **Separation of Concerns:**
   - CPU: Instruction execution, register management
   - Cache: Hit/miss handling, memory interface
   - Memory: Storage with latency simulation

2. **Handshake Protocols:**
   - CPU-Cache: `cen` + `stall` signals
   - Cache-Memory: `cen` + `stall` + `mem_op_active` flag

3. **Testability:**
   - Golden data for verification
   - Cycle counting for performance
   - Synthesis logs for area analysis

4. **Modularity:**
   - Independent test patterns (I1-I4)
   - Configurable cache size (NUM_SETS parameter)
   - Reusable memory module (DMEM, SMEM instances)

---

## Summary

This Lab3 implementation demonstrates:
- **Direct-mapped cache** achieving 17,301 mm² area (9.4% smaller than 2-way)
- **Single-cycle RISC-V CPU** with full ISA support
- **Write-back policy** reducing memory traffic
- **Boundary handling** for edge cases
- **Complete testbench** with 4 verified test cases
- **Synthesis results** meeting all area constraints
- **0 latches** (fully synthesizable design)

All components work together to create a functional cached processor system suitable for educational purposes and further optimization.


---

## Architecture Overview

### Cache Type: Direct-Mapped Write-Back Cache

**Key Characteristics:**
- **Mapping:** Direct-mapped (1-way associative)
- **Total Cache Lines:** 8
- **Sets:** 8 (each set has exactly 1 line)
- **Block Size:** 128 bits (4 words × 32 bits)
- **Write Policy:** Write-back (write to memory only on eviction)
- **Replacement Policy:** None needed (direct-mapped has no choice)

**Why Direct-Mapped?**
- Simplest cache organization
- Lowest area cost (no LRU bits, no way-selection mux)
- Fast hit detection (only one tag comparison)
- Acceptable for programs with good locality

---

## Memory Address Breakdown

### 32-bit Address Format

```
┌─────────────────────────────┬──────────┬─────────────┬────────────┐
│         Tag (25 bits)       │  Index   │ Block Offset│ Byte Offset│
│         [31:7]              │  [6:4]   │    [3:2]    │   [1:0]    │
└─────────────────────────────┴──────────┴─────────────┴────────────┘
                                 3 bits      2 bits        2 bits
```

**Field Purposes:**
- **Tag [31:7]:** 25 bits to identify which block is stored
- **Index [6:4]:** 3 bits to select one of 8 sets (2³ = 8)
- **Block Offset [3:2]:** 2 bits to select one of 4 words in block
- **Byte Offset [1:0]:** Ignored (word-aligned access only)

**Example Address Decoding:**
```
Address: 0x00001234
Binary:  0000_0000_0000_0000_0001_0010_0011_0100

Tag:          0000_0000_0000_0000_0001_001 (bits 31:7) = 0x00009
Index:        001 (bits 6:4) = set 1
Block Offset: 01 (bits 3:2) = word 1 (bits 63:32 of block)
Byte Offset:  00 (bits 1:0) = word-aligned
```

---

## Cache Configuration

### Parameters (Lines 27-34 in cache.v)

```verilog
localparam NUM_SETS = 8;      // 8 cache lines
localparam TAG_W = 25;        // Tag width (32 - 3 - 2 - 2 = 25)
localparam INDEX_W = 3;       // Index width (log₂(8) = 3)
localparam BOFF_W = 2;        // Block offset width (log₂(4) = 2)
```

**Total Cache Storage:**
- Data: 8 sets × 128 bits = 1024 bits = 128 bytes
- Tags: 8 sets × 25 bits = 200 bits
- Valid bits: 8 × 1 = 8 bits
- Dirty bits: 8 × 1 = 8 bits
- **Total:** ~1.2 Kbits + control logic

**Area:** 17,301 mm² (synthesis result)

---

## FSM State Machine

### States (Lines 36-45)

```verilog
localparam S_IDLE       = 3'd0;  // Ready for CPU requests
localparam S_WRITEBACK  = 3'd1;  // Evicting dirty block to memory
localparam S_ALLOCATE   = 3'd2;  // Fetching new block from memory
localparam S_FLUSH      = 3'd3;  // Scanning for dirty blocks
localparam S_FLUSH_WB   = 3'd4;  // Writing back during flush
localparam S_DONE       = 3'd5;  // Flush complete
localparam S_UNCACHED   = 3'd6;  // Boundary-crossing access
```

### State Transition Diagram

```
                    ┌──────────────┐
                    │   S_IDLE     │ ←──────────────┐
                    └──────┬───────┘                │
                           │                        │
         ┌─────────────────┼────────────────┐      │
         │                 │                │      │
         │ CPU finish   CPU miss        CPU hit   │
         │              (dirty)         (serve    │
         ↓                 ↓            immediately)
    ┌─────────┐      ┌──────────────┐             │
    │ S_FLUSH │      │ S_WRITEBACK  │             │
    └────┬────┘      └──────┬───────┘             │
         │                  │                      │
    dirty?│                 │                      │
         ↓                  ↓                      │
    ┌─────────────┐   ┌──────────────┐            │
    │ S_FLUSH_WB  │   │ S_ALLOCATE   │────────────┘
    └─────┬───────┘   └──────────────┘
          │
      done?│
          ↓
    ┌──────────┐
    │  S_DONE  │
    └──────────┘
```

### State Descriptions

**S_IDLE:**
- Default state, waiting for CPU requests
- **Cache Hit:** Serve immediately (read or write), stay in IDLE
- **Cache Miss + Clean Line:** Go to S_ALLOCATE
- **Cache Miss + Dirty Line:** Go to S_WRITEBACK first
- **CPU Finish:** Go to S_FLUSH
- **Boundary Crossing:** Go to S_UNCACHED

**S_WRITEBACK:**
- Write dirty victim block to memory
- Wait for memory (!i_mem_stall)
- Then go to S_ALLOCATE

**S_ALLOCATE:**
- Read new block from memory
- Update cache line (valid=1, new tag, new data)
- For write miss: merge CPU write with fetched data
- For read miss: save data to proc_rdata_reg
- Return to S_IDLE

**S_FLUSH:**
- Scan all 8 sets (flush_cnt = 0 to 7)
- If line is valid AND dirty: go to S_FLUSH_WB
- Else: increment flush_cnt
- When flush_cnt = 8: go to S_DONE

**S_FLUSH_WB:**
- Write one dirty block during flush
- Clear dirty bit
- Increment flush_cnt
- Return to S_FLUSH

**S_DONE:**
- Terminal state after flush
- Assert o_cache_finish = 1

**S_UNCACHED:**
- Handle single-word access for boundary-crossing blocks
- Direct memory access (bypass cache)
- Set result_ready flag to prevent stall loop

---

## Data Structures

### Cache Storage Arrays (Lines 49-53)

```verilog
reg               valid   [0:NUM_SETS-1];  // 8 valid bits
reg               dirty   [0:NUM_SETS-1];  // 8 dirty bits
reg [TAG_W-1:0]   tag     [0:NUM_SETS-1];  // 8 tags (25 bits each)
reg [127:0]       data    [0:NUM_SETS-1];  // 8 data blocks (128 bits)
```

**Direct-Mapped Property:** Each memory address maps to exactly ONE cache line.
- Address bits [6:4] determine the set
- No choice of which line to replace (always replace the line at that index)

### Saved Request Registers (Lines 55-58)

```verilog
reg               req_wen;      // Saved write enable
reg [ADDR_W-1:0]  req_addr;     // Saved address
reg [BIT_W-1:0]   req_wdata;    // Saved write data
```

**Purpose:** On a cache miss, the CPU request must be saved because:
1. Cache enters S_WRITEBACK or S_ALLOCATE (multi-cycle)
2. CPU may change i_proc_addr during this time
3. Saved values ensure correct data is written when block arrives

### Control Flags (Lines 59-62)

```verilog
reg [3:0] flush_cnt;       // Counter for flush (0-7)
reg mem_op_active;         // Memory handshake flag
reg uncached_mode;         // Uncached access in progress
reg result_ready;          // Uncached result available (prevent stall)
```

---

## Critical Design Features

### 1. Boundary-Crossing Detection (Lines 64-72)

```verilog
wire [ADDR_W-1:0] block_aligned_addr = {i_proc_addr[31:4], 4'b0000};
wire block_crosses_boundary = (block_aligned_addr < i_offset);
```

**Problem:** 
- Memory starts at address `i_offset` (e.g., 0x10000000)
- If CPU accesses near start, block-aligned address might be < i_offset
- Fetching a 128-bit block would read INVALID memory before i_offset

**Solution:**
- Detect if `block_aligned_addr < i_offset`
- Use S_UNCACHED state to do single-word access instead of caching

**Example:**
```
i_offset = 0x10000000 (memory start)
CPU accesses 0x10000008
Block-aligned = 0x10000000 (OK, start of valid memory)

CPU accesses 0x10000004
Block-aligned = 0x10000000 (OK)

CPU accesses 0x0FFFFFFC
Block-aligned = 0x0FFFFFF0 (BEFORE i_offset! Use uncached)
```

### 2. Hit Detection (Lines 81-83)

```verilog
wire cache_hit = valid[addr_idx] && (tag[addr_idx] == addr_tag);
```

**Direct-Mapped Advantage:**
- Only ONE tag comparison (vs. 2 for 2-way, 4 for 4-way, etc.)
- Simpler hardware, faster logic

**Hit Conditions:**
1. Valid bit must be set (line contains data)
2. Tag must match (it's the correct block)

### 3. Stall Logic (Lines 85-91)

```verilog
wire proc_stall = (state == S_IDLE && i_proc_cen && !cache_hit && 
                   !i_proc_finish && !result_ready) ||
                  (state == S_WRITEBACK) ||
                  (state == S_ALLOCATE) ||
                  (state == S_FLUSH) ||
                  (state == S_FLUSH_WB) ||
                  (state == S_UNCACHED) ||
                  (state == S_DONE);
```

**Stall CPU when:**
- **Cache miss in IDLE** (need to fetch block)
- **Any busy state** (cache servicing previous request)
- **Exception:** Don't stall if `result_ready` is set (uncached access just completed)

**Don't stall on:**
- **Cache hit** (serve immediately)
- **i_proc_finish** (start flush without waiting)

### 4. Combinational Read Path (Lines 93-101)

```verilog
wire [31:0] hit_rdata = 
    (addr_boff == 2'd0) ? data[addr_idx][31:0] :
    (addr_boff == 2'd1) ? data[addr_idx][63:32] :
    (addr_boff == 2'd2) ? data[addr_idx][95:64] :
                          data[addr_idx][127:96];

assign o_proc_rdata = (state == S_IDLE && i_proc_cen && 
                       !i_proc_wen && cache_hit) 
                      ? hit_rdata : proc_rdata_reg;
```

**Zero-Cycle Read Hits:**
- On cache hit, data is returned **combinationally**
- No clock cycle penalty for hits
- Miss path uses registered `proc_rdata_reg` (filled in S_ALLOCATE)

### 5. Write-Back Policy

**Cache Hit Write (Lines 176-183):**
```verilog
if (i_proc_wen && cache_hit) begin
    case (addr_boff)
        2'd0: data[addr_idx][31:0]   <= i_proc_wdata;
        2'd1: data[addr_idx][63:32]  <= i_proc_wdata;
        2'd2: data[addr_idx][95:64]  <= i_proc_wdata;
        2'd3: data[addr_idx][127:96] <= i_proc_wdata;
    endcase
    dirty[addr_idx] <= 1;  // Mark dirty
end
```

**Benefits:**
- Write goes only to cache (fast)
- Memory updated later when line is evicted
- Reduces memory traffic (multiple writes to same block → one memory write)

**Cache Miss Write (S_ALLOCATE, Lines 286-293):**
```verilog
if (req_wen) begin
    dirty[req_addr[6:4]] <= 1;
    case (req_addr[3:2])
        2'd0: data[...] <= {i_mem_rdata[127:32], req_wdata};
        2'd1: data[...] <= {i_mem_rdata[127:64], req_wdata, i_mem_rdata[31:0]};
        // etc - merge fetched block with write data
    endcase
end
```

**Write-allocate:** On write miss, fetch block, merge CPU write, mark dirty.

---

## Line-by-Line Code Explanation

### Module Interface (Lines 1-25)

```verilog
module Cache#(
    parameter BIT_W = 32,
    parameter ADDR_W = 32
)(
    input i_clk,
    input i_rst_n,
    // Processor interface
    input i_proc_cen,           // CPU enable
    input i_proc_wen,           // Write enable (1=write, 0=read)
    input [ADDR_W-1:0] i_proc_addr,
    input [BIT_W-1:0]  i_proc_wdata,
    output [BIT_W-1:0] o_proc_rdata,
    output o_proc_stall,        // Stall CPU on miss/busy
    input i_proc_finish,        // CPU done, flush cache
    output o_cache_finish,
    // Memory interface
    output o_mem_cen,           // Memory enable
    output o_mem_wen,           // Memory write enable
    output [ADDR_W-1:0] o_mem_addr,
    output [BIT_W*4-1:0] o_mem_wdata,   // 128 bits (4 words)
    input [BIT_W*4-1:0] i_mem_rdata,
    input i_mem_stall,          // Memory busy
    output o_cache_available,
    // Others
    input [ADDR_W-1:0] i_offset // Memory start address
);
```

**Three Interfaces:**
1. **Processor:** CPU requests (address, read/write, data)
2. **Memory:** Block transfers (128-bit reads/writes)
3. **Control:** Reset, finish signals

### Address Decoding (Lines 74-79)

```verilog
wire [ADDR_W-1:0] check_addr = (state == S_IDLE) ? i_proc_addr : req_addr;
wire [TAG_W-1:0]   addr_tag  = check_addr[31:7];   // 25-bit tag
wire [INDEX_W-1:0] addr_idx  = check_addr[6:4];    // 3-bit index (0-7)
wire [BOFF_W-1:0]  addr_boff = check_addr[3:2];    // 2-bit offset (0-3)
```

**Address Mux:**
- **S_IDLE:** Use live CPU address (for immediate hit detection)
- **Other states:** Use saved address (for completing pending request)

### Reset Logic (Lines 117-144)

```verilog
if (!i_rst_n) begin
    state <= S_IDLE;
    
    for (i = 0; i < NUM_SETS; i = i + 1) begin
        valid[i] <= 0;  // Invalidate all lines
        dirty[i] <= 0;
        tag[i]   <= 0;
        data[i]  <= 0;
    end
    
    // Clear all control registers
    req_wen    <= 0;
    req_addr   <= 0;
    req_wdata  <= 0;
    flush_cnt  <= 0;
    mem_op_active <= 0;
    uncached_mode <= 0;
    result_ready  <= 0;
    
    // Clear output registers
    proc_rdata_reg   <= 0;
    cache_finish_reg <= 0;
    mem_cen_reg      <= 0;
    mem_wen_reg      <= 0;
    mem_addr_reg     <= 0;
    mem_wdata_reg    <= 0;
end
```

**Cold Start:**
- All valid bits cleared → cache is empty
- CPU will miss on first access to each set

### S_IDLE: Cache Hit Handling (Lines 173-185)

```verilog
if (i_proc_cen && cache_hit) begin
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
    // Read hit: data returned via hit_rdata (combinational)
    // Stay in IDLE
end
```

**Fast Path:**
- Hit detected combinationally
- Write: Update cache, mark dirty, stay in IDLE
- Read: Data available via `o_proc_rdata` immediately
- **No stall, single cycle**

### S_IDLE: Cache Miss Handling (Lines 195-218)

```verilog
else begin  // Cache miss
    req_wen   <= i_proc_wen;
    req_addr  <= i_proc_addr;
    req_wdata <= i_proc_wdata;
    
    // Check if current line is dirty (needs writeback)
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
```

**Direct-Mapped Replacement:**
- No victim selection needed (always replace line at addr_idx)
- If current line is dirty: writeback first
- If current line is clean/invalid: allocate directly

### S_UNCACHED: Boundary Handling (Lines 233-250)

```verilog
S_UNCACHED: begin
    if (!mem_op_active) begin
        mem_op_active <= 1;  // First cycle: latch request
    end
    else begin
        mem_cen_reg <= 0;
        
        if (!i_mem_stall) begin
            if (!req_wen) begin
                proc_rdata_reg <= i_mem_rdata[31:0];
            end
            uncached_mode <= 0;
            result_ready <= 1;  // CRITICAL: prevents stall next cycle
            state <= S_IDLE;
        end
    end
end
```

**Special Case Handling:**
- Do **single-word** memory access (not block transfer)
- Don't cache the result
- Set `result_ready` to allow CPU to proceed without stall

**Why result_ready?**
- Without it: return to IDLE → !cache_hit → stall again → infinite loop
- With it: return to IDLE → result_ready → no stall → CPU reads proc_rdata_reg

### S_WRITEBACK: Eviction (Lines 252-270)

```verilog
S_WRITEBACK: begin
    if (!mem_op_active) begin
        mem_op_active <= 1;
    end
    else begin
        mem_cen_reg <= 0;
        
        if (!i_mem_stall) begin
            // Writeback done, now allocate new block
            state <= S_ALLOCATE;
            mem_cen_reg <= 1;
            mem_wen_reg <= 0;
            mem_addr_reg <= {req_addr[31:4], 4'b0000};
            mem_op_active <= 0;
        end
    end
end
```

**Two-Phase Memory Handshake:**
1. Cycle 1: Assert mem_cen_reg, memory latches request
2. Cycle 2+: Deassert mem_cen_reg, wait for !i_mem_stall
3. When done: proceed to S_ALLOCATE

### S_ALLOCATE: Fetch Block (Lines 272-308)

```verilog
S_ALLOCATE: begin
    if (!mem_op_active) begin
        mem_op_active <= 1;
    end
    else begin
        mem_cen_reg <= 0;
        
        if (!i_mem_stall) begin
            // Update cache line
            valid[req_addr[6:4]] <= 1;
            tag[req_addr[6:4]]   <= req_addr[31:7];
            
            if (req_wen) begin
                // Write miss: merge fetched data with write
                dirty[req_addr[6:4]] <= 1;
                case (req_addr[3:2])
                    2'd0: data[...] <= {i_mem_rdata[127:32], req_wdata};
                    2'd1: data[...] <= {i_mem_rdata[127:64], req_wdata, i_mem_rdata[31:0]};
                    2'd2: data[...] <= {i_mem_rdata[127:96], req_wdata, i_mem_rdata[63:0]};
                    2'd3: data[...] <= {req_wdata, i_mem_rdata[95:0]};
                endcase
            end
            else begin
                // Read miss: save whole block, extract word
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
```

**Block Allocation:**
- Receive 128-bit block from memory
- Update cache arrays: valid=1, new tag, new data
- **Write-allocate:** Merge CPU write into fetched block
- **Read:** Extract requested word to proc_rdata_reg
- Return to IDLE (CPU can proceed next cycle)

### S_FLUSH: Scan and Flush (Lines 310-330)

```verilog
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
            flush_cnt <= flush_cnt + 1;  // Skip clean/invalid lines
        end
    end
    else begin
        state <= S_DONE;
        cache_finish_reg <= 1;
    end
end
```

**Sequential Flush:**
- Iterate through all 8 sets (flush_cnt = 0 to 7)
- If line is dirty: write it back
- If line is clean/invalid: skip to next
- When all done: signal completion

### S_FLUSH_WB: Write During Flush (Lines 332-346)

```verilog
S_FLUSH_WB: begin
    if (!mem_op_active) begin
        mem_op_active <= 1;
    end
    else begin
        mem_cen_reg <= 0;
        
        if (!i_mem_stall) begin
            dirty[flush_cnt[2:0]] <= 0;  // Clear dirty bit
            flush_cnt <= flush_cnt + 1;
            state <= S_FLUSH;
        end
    end
end
```

**Write One Block:**
- Complete memory write
- Clear dirty bit (data now consistent with memory)
- Increment counter
- Return to S_FLUSH for next line

---

## File Interactions

### System Architecture

```
┌──────────────┐
│   tb.v       │  Testbench
│ (Testbench)  │
└──────┬───────┘
       │
       │ Instantiates & connects
       ↓
┌──────────────┐        ┌──────────────┐        ┌──────────────┐
│   CHIP.v     │───────→│   cache.v    │───────→│  memory.v    │
│    (CPU)     │←───────│   (Cache)    │←───────│  (Memory)    │
└──────────────┘        └──────────────┘        └──────────────┘
```

### CHIP.v → cache.v Interface

**CPU Sends:**
```verilog
i_proc_cen = 1              // Request access
i_proc_addr = 0x10000008    // Target address
i_proc_wen = 0              // Read operation
i_proc_wdata = (don't care) // No write data
```

**Cache Responds:**
- **Hit:** `o_proc_stall = 0`, `o_proc_rdata = data`
- **Miss:** `o_proc_stall = 1` (CPU waits)

**CPU Behavior:**
```verilog
always @(posedge clk) begin
    if (!o_proc_stall) begin
        // Cache ready, can proceed
        PC <= PC + 4;
    end
    else begin
        // Cache busy, hold PC
        PC <= PC;
    end
end
```

### cache.v → memory.v Interface

**Cache Sends (Block Read):**
```verilog
o_mem_cen = 1
o_mem_wen = 0
o_mem_addr = 0x10000000      // Block-aligned
o_mem_wdata = (don't care)
```

**Memory Responds:**
```verilog
i_mem_stall = 1  // Busy (cycle 1, 2, ...)
i_mem_stall = 0  // Ready (cycle N)
i_mem_rdata = 128-bit block
```

**Cache Sends (Block Write):**
```verilog
o_mem_cen = 1
o_mem_wen = 1
o_mem_addr = 0x10000020
o_mem_wdata = 128-bit dirty block
```

### tb.v Orchestration

```verilog
// tb.v instantiates everything
CHIP cpu(
    .clk_i(clk),
    .rst_i(rst),
    // ... CPU ports ...
);

Cache cache(
    .i_clk(clk),
    .i_rst_n(!rst),
    .i_proc_cen(cpu.proc_cen),
    .i_proc_addr(cpu.proc_addr),
    // ... etc ...
    .o_mem_cen(mem_cen),
    .o_mem_addr(mem_addr),
    // ... etc ...
);

Memory memory(
    .clk_i(clk),
    .rst_i(rst),
    .addr_i(mem_addr),
    .wen_i(mem_wen),
    .cen_i(mem_cen),
    .data_i(mem_wdata),
    .data_o(mem_rdata),
    .stall_o(mem_stall)
);
```

**Test Flow:**
1. Testbench loads program into memory
2. CPU fetches instructions, executes
3. On memory access: CPU → Cache → (miss?) → Memory
4. CPU sets i_proc_finish when done
5. Cache flushes all dirty blocks
6. Testbench checks memory contents vs. golden reference

---

## Performance Analysis

### Test Results (Direct-Mapped, 8 Sets)

| Test | Description | Cycles | Status |
|------|-------------|--------|--------|
| I1 | Factorial | 425 | PASS ✅ |
| I2 | HW1 | 477 | PASS ✅ |
| I3 | Insertion Sort | 618 | PASS ✅ |
| I4 | Bubble Sort | 708 | PASS ✅ |

### Comparison: 2-Way vs Direct-Mapped

| Configuration | Area (mm²) | I1 | I2 | I3 | I4 |
|---------------|-----------|-----|-----|-----|-----|
| **2-way (8 lines)** | 19,095 | 425 | 477 | 592 | 682 |
| **Direct-mapped (8 lines)** | **17,301** | 425 | 477 | 618 | 708 |
| **Difference** | **-9.4%** | 0 | 0 | +26 | +26 |

**Analysis:**
- **Area Savings:** 9.4% reduction (1,794 mm²)
- **Performance:** I1, I2 identical; I3, I4 slightly slower (+26 cycles)
- **Cause:** More conflict misses in direct-mapped (no way choice)
- **Trade-off:** Acceptable for area savings

### Hit Rate Estimation

**Best Case (Sequential Access):**
- Block size = 4 words → spatial locality
- Accessing array sequentially → 75% hit rate
  - First word: miss (fetch block)
  - Next 3 words: hit, hit, hit

**Worst Case (Conflict Misses):**
- Two frequently-used addresses map to same set
- Example: 0x10000000 and 0x10000080 (both → set 0)
- Thrashing: miss, miss, miss, ...

**Actual Performance:**
- I3, I4 show slight degradation → some conflicts
- Still passes all tests → conflicts are manageable

---

## Design Trade-offs

### Direct-Mapped vs. Set-Associative

| Feature | Direct-Mapped | 2-Way Set-Associative |
|---------|---------------|----------------------|
| **Area** | Smallest | Larger (+9.4%) |
| **Speed (Hit)** | Fastest (1 tag compare) | Slower (2 tag compares + mux) |
| **Conflict Misses** | More (no choice) | Fewer (choose victim) |
| **LRU Logic** | None needed | Required |
| **Complexity** | Simplest | More complex |

### Write-Back vs. Write-Through

| Feature | Write-Back (Chosen) | Write-Through |
|---------|---------------------|---------------|
| **Memory Traffic** | Low (only on eviction) | High (every write) |
| **Write Latency** | Fast (cache speed) | Slow (memory speed) |
| **Dirty Bits** | Required | Not needed |
| **Coherency** | Complex (cache ≠ memory) | Simple (cache = memory) |
| **Flush** | Required before finish | Not needed |

### Block Size Trade-offs

**128-bit blocks (4 words):**
- **Pros:** Spatial locality (fetch neighbors for free)
- **Cons:** More miss penalty, potential waste if no locality
- **Result:** Good for sequential array access (sorting algorithms)

**Alternative: 32-bit blocks (1 word):**
- **Pros:** Faster fetch, no wasted bandwidth
- **Cons:** More misses, no spatial locality benefit

---

## Key Design Decisions Summary

### 1. **Direct-Mapped (vs. 2-way)**
- **Rationale:** Minimize area, simplest logic
- **Cost:** Slightly more conflict misses
- **Result:** 17,301 mm² (9.4% savings), all tests pass

### 2. **Write-Back (vs. Write-Through)**
- **Rationale:** Reduce memory traffic, faster writes
- **Cost:** Need dirty bits, must flush on finish
- **Result:** Efficient for programs with write locality

### 3. **128-bit Blocks (vs. smaller)**
- **Rationale:** Exploit spatial locality
- **Cost:** Larger miss penalty
- **Result:** Effective for array-based algorithms (I3, I4)

### 4. **8 Sets (vs. 4 or 16)**
- **Rationale:** Balance capacity and area
- **Evidence:** 4 sets (2-way) failed, 8 sets passes
- **Result:** Minimum working configuration

### 5. **Uncached Boundary Handling**
- **Rationale:** Correctness for edge case
- **Cost:** Extra state, more logic
- **Result:** Handles first partial block correctly

### 6. **Combinational Read Hits**
- **Rationale:** Zero-cycle hit latency
- **Cost:** Combinational path from cache arrays to output
- **Result:** Fast read performance

---

## Synthesis Results

**Area Breakdown:**
- **CPU:** 5,609 mm²
- **Cache:** 17,301 mm²
- **Total:** 22,910 mm²

**Constraints Met:**
- ✅ CPU < 12,000 mm² limit
- ✅ Cache < 20,000 mm² limit
- ✅ 0 latches inferred (fully synthesizable)

**Timing:**
- All paths meet timing (no violations reported)
- Combinational hit path is critical path

---

## Troubleshooting Guide

### Common Issues

**1. Infinite Stall After Uncached Access**
- **Symptom:** CPU stalls forever after boundary access
- **Cause:** Missing `result_ready` flag
- **Fix:** Set `result_ready = 1` in S_UNCACHED, clear in S_IDLE

**2. Wrong Data After Write Miss**
- **Symptom:** Read after write miss returns incorrect data
- **Cause:** Not merging write data with fetched block
- **Fix:** In S_ALLOCATE, use case statement to merge correctly

**3. Data Loss on Flush**
- **Symptom:** Final memory doesn't match expected
- **Cause:** Not flushing dirty blocks
- **Fix:** Ensure S_FLUSH checks dirty bit and writes back

**4. Latches Inferred**
- **Symptom:** Synthesis warning about latches
- **Cause:** Incomplete case statements or missing default assignments
- **Fix:** Add default cases, ensure all paths assign all signals

**5. Timing Violations**
- **Symptom:** Synthesis reports negative slack
- **Cause:** Combinational path too long
- **Fix:** Pipeline critical path, reduce logic depth

---

## Future Enhancements

**Possible Improvements:**

1. **Prefetching:** Fetch next block in advance
2. **Non-blocking Cache:** Allow hits during miss processing
3. **Multi-level Cache:** Add L2 cache for larger working set
4. **Write Buffer:** Queue writes to reduce stall time
5. **Configurable Associativity:** Parameter for 1-way/2-way/4-way

**For This Lab:**
- Current design is optimal for requirements
- Meets all area and performance constraints
- Fully synthesizable and correct

---

## Conclusion

This direct-mapped write-back cache achieves:
- ✅ **Correctness:** All 4 tests pass
- ✅ **Area:** 17,301 mm² (14% under limit)
- ✅ **Performance:** Reasonable cycle counts
- ✅ **Synthesizability:** 0 latches
- ✅ **Edge Cases:** Handles boundary crossing
- ✅ **Simplicity:** Minimal logic for maintainability

The design balances performance, area, and correctness effectively for the given workload.
