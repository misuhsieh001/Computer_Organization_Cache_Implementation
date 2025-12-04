# Lab 3 Report - Complete Package

## ✅ COMPLETED FOR YOU

### 1. Data Collection
- **File**: `REPORT_DATA.txt` - All analysis results and findings
- **File**: `cache_size_results.txt` - Detailed raw data from testing

### 2. Graph Data (Ready to Plot)
- **File**: `graph1_size_vs_cycles.csv` - Import to Excel/Sheets for Pareto graph
- **File**: `graph2_size_vs_area.csv` - Import to Excel/Sheets for area graph

### 3. Documentation
- **File**: `CACHE_DESIGN_GUIDE.md` - Complete cache design explanation
- **File**: `CODE_EXPLANATION.md` - Line-by-line code explanation

---

## 📊 HOW TO CREATE GRAPHS

### Option 1: Google Sheets / Excel
1. Open Google Sheets or Excel
2. Import `graph1_size_vs_cycles.csv`
3. Select data → Insert → Chart → Line Chart
4. Customize: Title "Cache Size vs Latency", X-axis "Cache Lines", Y-axis "Cycles"
5. Repeat for `graph2_size_vs_area.csv` with title "Cache Size vs Area"

### Option 2: Online Tool
1. Go to https://www.chartgo.com/create/line-chart
2. Copy-paste data from CSV files
3. Generate and download graphs

---

## 📋 REPORT CHECKLIST

### Section 1: CPU and Cache Explanation (10%)
Copy/adapt from:
- `CACHE_DESIGN_GUIDE.md` - sections on architecture and design
- `CODE_EXPLANATION.md` - for technical details

**IMPORTANT**: State that implementation was assisted by AI (GitHub Copilot)

### Section 2: Synthesizability Screenshot
Already have the data - take screenshot of:
```bash
python3 parse.py
```
Shows:
- CPU: 5612.866 mm², 0 latches
- Cache: 19094.544 mm², 0 latches

### Section 3: Development Environment
State:
- **OS**: Linux (Ubuntu)
- **Tools**: Icarus Verilog, Yosys, Make, Docker
- **IDE**: VS Code

### Section 4: Pareto Figure (Cache Size vs Cycles)
- Import `graph1_size_vs_cycles.csv` to create graph
- Shows flat line at 682 cycles for 8, 16, 32 cache lines
- Add note: "Smaller caches (2, 4 lines) timeout/fail"
- Paste PASS screenshot from test output

### Section 5: Area Figure (Cache Size vs Area)
- Import `graph2_size_vs_area.csv` to create graph
- Shows linear growth: 7.2K → 41K mm²
- Include all 5 data points (2, 4, 8, 16, 32 lines)

---

## 📸 SCREENSHOTS NEEDED

1. **Synthesis Results** (run: `python3 parse.py`)
   ```
   CPU: 5612.866 mm²
   Cache: 19094.544 mm²
   Latch inferred count: 0
   ```

2. **Test Results** (run: `make run`)
   ```
   1: Passed
   2: Passed
   3: Passed
   4: Passed
   ```

3. **Your IDE/Terminal** showing code files

---

## 📊 KEY DATA SUMMARY

### Test Results (Current Configuration: 4 sets, 8 lines)
| Test | Description | Cycles | Status |
|------|-------------|--------|--------|
| I1   | Factorial   | 425    | PASS   |
| I2   | Arithmetic  | 477    | PASS   |
| I3   | Insert Sort | 592    | PASS   |
| I4   | Bubble Sort | 682    | PASS   |
| **Total** | | **2,176** | **4/4** |

### Cache Size Analysis
| Lines | Sets | I4 Cycles | Cache Area (mm²) | Status |
|-------|------|-----------|------------------|--------|
| 2     | 1    | TIMEOUT   | 7,277.49         | FAIL   |
| 4     | 2    | TIMEOUT   | 11,775.02        | FAIL   |
| 8     | 4    | 682       | 19,094.54        | ✅ PASS |
| 16    | 8    | 682       | 26,509.03        | PASS   |
| 32    | 16   | 682       | 41,034.22        | PASS   |

### Area Summary
- CPU alone: 5,612.87 mm²
- Optimal cache (8 lines): 19,094.54 mm²
- **Total system: 24,707.41 mm²**
- Within spec: < 20,000 mm² for cache ✅

---

## 💡 DISCUSSION POINTS FOR REPORT

1. **Why smaller caches fail:**
   - Insufficient capacity for program working set
   - Excessive conflict misses
   - Thrashing causes timeout

2. **Performance saturation:**
   - Working set of I4 fits in 8 cache lines
   - No benefit from larger cache
   - Demonstrates locality of reference

3. **Design decisions:**
   - Write-back vs write-through: Reduces memory traffic
   - 2-way vs direct-mapped: Reduces conflict misses
   - LRU replacement: Good balance of simplicity and effectiveness
   - Special uncached handling: Solves boundary-crossing issue

4. **Area-performance tradeoff:**
   - 8 lines: Best performance/area ratio
   - 16+ lines: Same performance, more area
   - Optimal: 4 sets × 2 ways = 8 total lines

---

## 🎯 FINAL SUBMISSION FILES

**Create zip file with:**
```
studentID_lab3/
├── src/
│   ├── cache.v      (your implementation)
│   └── CHIP.v       (your CPU)
└── studentID_lab3_report.pdf
```

**DO NOT include:**
- tb.v, memory.v, Regfile.v (supplied files)
- .md documentation files
- Log files
- Temporary files

---

## ⚠️ IMPORTANT REMINDERS

1. ✅ All 4 tests must PASS
2. ✅ 0 latches (synthesizable)
3. ✅ Cache area < 20,000 mm² ✅ (19,094.54 mm²)
4. ✅ At least 4 different cache sizes tested (we tested 5)
5. ⚠️ Must acknowledge AI assistance in report
6. ⚠️ Deadline: 2025/12/9 23:59

---

## 📞 IF YOU NEED HELP

Check the documentation:
- `CACHE_DESIGN_GUIDE.md` - High-level design explanation
- `CODE_EXPLANATION.md` - Detailed code walkthrough
- `REPORT_DATA.txt` - All numbers for your report

All data is collected and ready. You just need to:
1. Create the two graphs from the CSV files
2. Take the 3 screenshots
3. Write up the explanations (can adapt from the .md files)
4. Assemble into PDF report
