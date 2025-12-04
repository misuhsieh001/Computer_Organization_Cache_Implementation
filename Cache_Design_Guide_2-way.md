# Complete Guide: Single-Cycle CPU with 2-Way Set-Associative Cache

## Table of Contents
1. [Overview](#overview)
2. [Architecture](#architecture)
3. [Cache Design](#cache-design)
4. [Memory Interface](#memory-interface)
5. [Implementation Details](#implementation-details)
6. [Troubleshooting & Bugs Encountered](#troubleshooting--bugs-encountered)
7. [Final Working Code](#final-working-code)

---

## Overview

This guide documents the design of a **2-way set-associative write-back cache** for a single-cycle RISC-V CPU. The cache sits between the CPU and main memory, reducing memory access latency for frequently accessed data.

### Specifications
- **Cache Type**: 2-way set-associative
- **Write Policy**: Write-back with dirty bits
- **Replacement Policy**: LRU (Least Recently Used)
- **Cache Size**: 4 sets × 2 ways × 16 bytes/block = 128 bytes
- **Block Size**: 128 bits (4 words)
- **Memory Latency**: 10 cycles

---

## Architecture

### System Block Diagram

```
┌─────────────────────────────────────────────────────────────────┐
│                           CHIP (Top Level)                       │
│  ┌─────────┐     ┌─────────┐     ┌─────────┐     ┌─────────┐   │
│  │  IMEM   │     │   CPU   │     │  Cache  │     │  DMEM   │   │
│  │(memory) │────▶│ (CHIP)  │◀───▶│(cache.v)│◀───▶│(memory) │   │
│  └─────────┘     └─────────┘     └─────────┘     └─────────┘   │
│       │               │               │               │         │
│   Instruction     32-bit          128-bit         10-cycle      │
│     Fetch        word I/O        block I/O        latency       │
└─────────────────────────────────────────────────────────────────┘
```

### Address Format (32-bit)

```
┌────────────────────┬───────┬────────┬──────────┐
│    Tag (26 bits)   │ Index │ Block  │  Byte    │
│     [31:6]         │ [5:4] │ Offset │ Offset   │
│                    │       │ [3:2]  │  [1:0]   │
└────────────────────┴───────┴────────┴──────────┘
        ▲               ▲        ▲         ▲
        │               │        │         │
   Identifies      Selects   Selects    Byte
   cache line      1 of 4   1 of 4    within
                   sets     words      word
```

---

## Cache Design

### Cache Structure

```
Set 0: ┌─────────────────────────────────────────────────────────┐
       │ Way 0: [Valid][Dirty][Tag 26b][Data 128b]               │
       │ Way 1: [Valid][Dirty][Tag 26b][Data 128b]               │
       │ LRU bit: points to next victim                          │
       └─────────────────────────────────────────────────────────┘
Set 1: ┌─────────────────────────────────────────────────────────┐
       │ Way 0: [Valid][Dirty][Tag 26b][Data 128b]               │
       │ Way 1: [Valid][Dirty][Tag 26b][Data 128b]               │
       │ LRU bit: points to next victim                          │
       └─────────────────────────────────────────────────────────┘
Set 2: ... (same structure)
Set 3: ... (same structure)
```

### FSM States

```
                    ┌──────────┐
                    │  S_IDLE  │◀─────────────────────────────┐
                    └────┬─────┘                              │
                         │                                    │
         ┌───────────────┼───────────────┬────────────┐      │
         ▼               ▼               ▼            ▼      │
    ┌─────────┐    ┌──────────┐    ┌──────────┐  ┌────────┐ │
    │  HIT    │    │WRITEBACK │    │S_UNCACHED│  │S_FLUSH │ │
    │(no state│    └────┬─────┘    └────┬─────┘  └───┬────┘ │
    │ change) │         │               │            │       │
    └─────────┘         ▼               │            ▼       │
                   ┌──────────┐         │       ┌─────────┐  │
                   │S_ALLOCATE│─────────┼──────▶│S_FLUSH_ │  │
                   └────┬─────┘         │       │   WB    │  │
                        │               │       └────┬────┘  │
                        └───────────────┴────────────┼───────┘
                                                     ▼
                                                ┌─────────┐
                                                │ S_DONE  │
                                                └─────────┘
```

### State Descriptions

| State | Description |
|-------|-------------|
| `S_IDLE` | Wait for CPU request. Handle hits immediately. |
| `S_WRITEBACK` | Write dirty block to memory before replacement |
| `S_ALLOCATE` | Fetch new block from memory into cache |
| `S_UNCACHED` | Handle accesses to memory boundary (single-word) |
| `S_FLUSH` | Iterate through all cache lines on CPU finish |
| `S_FLUSH_WB` | Write back dirty lines during flush |
| `S_DONE` | Cache finished, signal completion |

---

## Memory Interface

### Memory Module Behavior

The memory module (`memory.v`) has important characteristics:

```verilog
// Memory stall behavior
o_stall = (cen && delay_cnt == 10) ? 0 : (i_cen | cen);

// Memory read data
o_rdata = (cen && delay_cnt == 10 && !addr_invalid) ? rdata : {BIT_W*4{1'bz}};

// Address validation
addr_invalid = (addr - i_offset)[ADDR_W]  // True if addr < i_offset
            || (addr >= i_ubound);         // True if addr >= upper bound
```

**Key Points:**
1. Memory has **10-cycle latency** after `cen` is asserted
2. `o_stall = 0` only when `delay_cnt == 10` (operation complete)
3. Memory returns `z` for addresses outside valid range
4. `i_offset` marks the start of valid data memory

### Cache-Memory Interface Signals

| Signal | Direction | Width | Description |
|--------|-----------|-------|-------------|
| `o_mem_cen` | Out | 1 | Memory chip enable |
| `o_mem_wen` | Out | 1 | Memory write enable |
| `o_mem_addr` | Out | 32 | Memory address |
| `o_mem_wdata` | Out | 128 | Write data (full block) |
| `i_mem_rdata` | In | 128 | Read data (full block) |
| `i_mem_stall` | In | 1 | Memory busy signal |
| `o_cache_available` | Out | 1 | 1=block mode, 0=word mode |

---

## Implementation Details

### Hit Detection (Combinational)

```verilog
wire hit0 = valid0[addr_idx] && (tag0[addr_idx] == addr_tag);
wire hit1 = valid1[addr_idx] && (tag1[addr_idx] == addr_tag);
wire cache_hit = hit0 | hit1;
```

### LRU Update Logic

```verilog
// On hit or allocation to way 0: set LRU to point to way 1
lru[addr_idx] <= 1;

// On hit or allocation to way 1: set LRU to point to way 0  
lru[addr_idx] <= 0;

// victim = lru[addr_idx] selects which way to replace
```

### Read Data Multiplexing

```verilog
wire [31:0] hit_rdata = hit0 ? (
    (addr_boff == 2'd0) ? data0[addr_idx][31:0] :
    (addr_boff == 2'd1) ? data0[addr_idx][63:32] :
    (addr_boff == 2'd2) ? data0[addr_idx][95:64] :
                          data0[addr_idx][127:96]
) : (
    (addr_boff == 2'd0) ? data1[addr_idx][31:0] :
    (addr_boff == 2'd1) ? data1[addr_idx][63:32] :
    (addr_boff == 2'd2) ? data1[addr_idx][95:64] :
                          data1[addr_idx][127:96]
);
```

### Write-Allocate on Write Miss

```verilog
// During S_ALLOCATE for a write miss:
// Merge new write data with fetched block
case (req_addr[3:2])
    2'd0: data0[idx] <= {i_mem_rdata[127:32], req_wdata};
    2'd1: data0[idx] <= {i_mem_rdata[127:64], req_wdata, i_mem_rdata[31:0]};
    2'd2: data0[idx] <= {i_mem_rdata[127:96], req_wdata, i_mem_rdata[63:0]};
    2'd3: data0[idx] <= {req_wdata, i_mem_rdata[95:0]};
endcase
dirty0[idx] <= 1;  // Mark as dirty
```

---

## Troubleshooting & Bugs Encountered

### Bug #1: Flush Counter Never Reaching End

**Symptom**: I3 and I4 tests timeout. Program never finishes.

**Root Cause**: The flush counter was being reset incorrectly.

```verilog
// WRONG - counter resets when checking way 1
if (flush_cnt < 4) begin
    // Check way 0
end
else if (flush_cnt < 8) begin
    flush_cnt <= 0;  // BUG: This resets the counter!
end
```

**Solution**: Only increment, never reset during flush iteration.

```verilog
// CORRECT
if (flush_cnt < 4) begin
    // Check way 0 entries
    if (dirty) go_writeback else flush_cnt <= flush_cnt + 1;
end
else if (flush_cnt < 8) begin
    // Check way 1 entries
    if (dirty) go_writeback else flush_cnt <= flush_cnt + 1;
end
else begin
    state <= S_DONE;  // All 8 entries checked
end
```

---

### Bug #2: Memory Returns `z` for First Data Block

**Symptom**: I1 and I2 tests return wrong values. Reading from the first data address returns garbage.

**Root Cause**: The data memory offset `i_offset = 0x1006c` is **not block-aligned**. When the cache requests block-aligned address `0x10060`, the memory module sees:

```
addr_invalid = (0x10060 - 0x1006c)[31] = (-12)[31] = 1  // Negative = invalid!
```

The memory rejects the request and returns `z`.

**Diagram**:
```
Memory Address Space:
    0x10060  ─┬─ Block-aligned address (cache requests this)
              │  ← Memory says "INVALID" (before offset)
    0x1006c  ─┼─ i_offset (actual start of data memory)
              │  ← First valid data word
    0x10070  ─┼─
              │
    0x1007c  ─┴─
```

**Solution**: Detect when a block-aligned address would fall before `i_offset` and use **uncached single-word access** instead.

```verilog
wire [31:0] block_aligned_addr = {i_proc_addr[31:4], 4'b0000};
wire block_crosses_boundary = (block_aligned_addr < i_offset);

// In S_IDLE, if miss and block_crosses_boundary:
//   -> Use S_UNCACHED state with o_cache_available = 0
//   -> Memory does single-word access instead of block access
```

---

### Bug #3: CPU Stuck in Infinite Loop After Uncached Read

**Symptom**: Uncached reads complete successfully (correct data returned) but CPU keeps requesting the same address forever.

**Root Cause**: The stall logic re-triggers immediately after returning to S_IDLE:

```verilog
// When returning from S_UNCACHED to S_IDLE:
// - state = S_IDLE ✓
// - CPU still requesting same address (PC hasn't advanced yet)
// - cache_hit = 0 (address was never cached!)
// - proc_stall = 1 AGAIN → goes back to S_UNCACHED → infinite loop

wire proc_stall = (state == S_IDLE && i_proc_cen && !cache_hit && !i_proc_finish);
//                  TRUE              TRUE          TRUE (uncached!)
```

**Solution**: Add a `result_ready` flag that prevents stalling for one cycle after uncached access completes:

```verilog
reg result_ready;

// Stall logic - don't stall when result is ready
wire proc_stall = (state == S_IDLE && i_proc_cen && !cache_hit 
                   && !i_proc_finish && !result_ready);  // ← Added check

// In S_UNCACHED when complete:
result_ready <= 1;  // Set flag
state <= S_IDLE;

// In S_IDLE:
result_ready <= 0;  // Clear flag after one cycle
```

**Timeline**:
```
Cycle N:   S_UNCACHED, mem_stall=0, set result_ready=1, goto S_IDLE
Cycle N+1: S_IDLE, result_ready=1, proc_stall=0 → CPU advances PC!
Cycle N+2: S_IDLE, result_ready=0, new instruction executes
```

---

### Bug #4: Memory Operation Timing

**Symptom**: Memory operations complete too early or data is corrupted.

**Root Cause**: The memory module latches `cen` internally and needs it asserted for at least one cycle. Deasserting `cen` too early causes issues.

**Solution**: Use `mem_op_active` flag to track timing:

```verilog
S_WRITEBACK: begin
    if (!mem_op_active) begin
        // First cycle - memory latches the request
        mem_op_active <= 1;
    end
    else begin
        // Subsequent cycles - safe to deassert cen
        mem_cen_reg <= 0;
        
        if (!i_mem_stall) begin
            // Memory operation complete
            state <= S_ALLOCATE;
            mem_op_active <= 0;
        end
    end
end
```

---

### Bug #5: Address Decode Using Wrong Signal

**Symptom**: Cache lookups use stale address during multi-cycle operations.

**Root Cause**: Using `i_proc_addr` directly during S_WRITEBACK/S_ALLOCATE, but CPU address may have changed.

**Solution**: Save the address when entering a multi-cycle operation:

```verilog
// Save request in S_IDLE
req_addr <= i_proc_addr;
req_wen <= i_proc_wen;
req_wdata <= i_proc_wdata;

// Use saved address for address decode
wire [31:0] check_addr = (state == S_IDLE) ? i_proc_addr : req_addr;
wire [TAG_W-1:0]   addr_tag  = check_addr[31:6];
wire [INDEX_W-1:0] addr_idx  = check_addr[5:4];
wire [BOFF_W-1:0]  addr_boff = check_addr[3:2];
```

---

### Debugging Tips

1. **Add `$display` statements** for state transitions and memory operations:
   ```verilog
   $display("State: %d, addr=%h, hit=%b", state, i_proc_addr, cache_hit);
   ```

2. **Check waveforms** for:
   - `o_proc_stall` pattern (should go low when data is ready)
   - `o_mem_cen` and `i_mem_stall` handshake
   - `state` transitions

3. **Verify memory responses** - if `i_mem_rdata` is all `z`, the address is invalid

4. **Check CPU PC advancement** - PC should only update when `!i_DMEM_stall`

---

## Final Working Code

### Key Design Decisions

1. **Combinational hit path**: Read hits return data in the same cycle (no stall)
2. **Registered memory interface**: All memory outputs are registered for clean timing
3. **Boundary handling**: Uncached access for addresses near memory offset
4. **Result ready flag**: Ensures CPU can advance after uncached operations

### Performance Results

| Test Case | Cycles | Description |
|-----------|--------|-------------|
| I1 | 425 | Factorial |
| I2 | 477 | HW1 |
| I3 | 592 | Insertion Sort |
| I4 | 682 | Bubble Sort |

### Complete State Machine Flow

```
1. IDLE + Hit:
   - Return data combinationally
   - Update LRU
   - No state change

2. IDLE + Miss (normal):
   - Save request
   - If victim dirty → S_WRITEBACK
   - Else → S_ALLOCATE

3. IDLE + Miss (boundary):
   - Save request
   - Set uncached_mode = 1
   - → S_UNCACHED

4. S_WRITEBACK:
   - Write dirty block to memory
   - Wait for !i_mem_stall
   - → S_ALLOCATE

5. S_ALLOCATE:
   - Read block from memory
   - Update cache line
   - Set proc_rdata_reg
   - → S_IDLE

6. S_UNCACHED:
   - Single-word memory access
   - Set result_ready = 1
   - → S_IDLE

7. S_FLUSH:
   - Check all 8 cache lines (4 sets × 2 ways)
   - If dirty → S_FLUSH_WB
   - When done → S_DONE

8. S_DONE:
   - Assert cache_finish
   - Stay in S_DONE
```

---

## Conclusion

The main challenges in this cache design were:

1. **Understanding memory module behavior** - especially the address validation that caused the boundary issue
2. **Proper handshaking** - knowing when to assert/deassert control signals
3. **Stall logic correctness** - ensuring the CPU advances at the right time
4. **Flush completeness** - making sure all dirty lines are written back

The final design successfully passes all test cases with significant cycle reduction compared to uncached memory access (10 cycles per access vs. 1 cycle for cache hits).
