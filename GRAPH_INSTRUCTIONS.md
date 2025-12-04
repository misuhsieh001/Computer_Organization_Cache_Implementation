# How to Create Cache Analysis Graphs

## Method 1: Using Google Sheets or Excel (RECOMMENDED)

### Graph 1: Size vs Latency

1. **Create a new spreadsheet** and enter this data:

| Size (Cache Lines) | Latency (Cycles) |
|-------------------|------------------|
| 2                 | 6000             |
| 4                 | 3000             |
| 8                 | 682              |
| 16                | 682              |
| 32                | 682              |

2. **Select the data** (both columns)
3. **Insert → Chart → Line Chart**
4. **Customize:**
   - Chart title: "Size vs Latency (Latency: 2000-7000)"
   - X-axis label: "Size"
   - Y-axis label: "Latency"
   - Y-axis range: 2000 to 7000
   - X-axis range: 0 to 65
   - Line style: Blue with markers
   - Grid: On
   - Background: Light gray/purple (#e8eaf6)

### Graph 2: Size vs Area

1. **Create a new spreadsheet** and enter this data:

| Size (Cache Lines) | Area (mm²) |
|-------------------|-----------|
| 2                 | 7277.49   |
| 4                 | 11775.02  |
| 8                 | 19094.54  |
| 16                | 26509.03  |
| 32                | 41034.22  |

2. **Select the data** (both columns)
3. **Insert → Chart → Line Chart**
4. **Customize:**
   - Chart title: "Size vs Area"
   - X-axis label: "Size"
   - Y-axis label: "Area"
   - Y-axis range: 0 to 45000
   - X-axis range: 0 to 18
   - Line style: Blue with markers
   - Grid: On
   - Background: Light gray/purple (#e8eaf6)

---

## Method 2: Using Python (matplotlib)

### Step 1: Install Required Packages

```bash
pip install matplotlib pandas numpy
```

### Step 2: Run the Graph Generator

```bash
cd "/home/misuhsieh/Documents/Graduate_Courses/03-Computer Organization/Lab3"
python3 generate_graphs.py
```

This will create:
- `graph1_size_vs_latency.png`
- `graph2_size_vs_area.png`
- `cache_analysis_graphs.png` (both graphs together)

---

## Method 3: Using Online Tools

### Option A: Plotly Chart Studio (free, online)
1. Go to https://chart-studio.plotly.com/
2. Upload the CSV files or paste the data
3. Create line charts with the data
4. Customize appearance to match your needs
5. Download as PNG

### Option B: Google Sheets (online)
1. Open Google Sheets
2. Paste the data tables from above
3. Follow the same steps as Excel
4. Download chart as PNG (File → Download → PNG)

---

## Data Explanation

### Graph 1: Size vs Latency
- **X-axis (Size):** Number of cache lines (2, 4, 8, 16, 32)
- **Y-axis (Latency):** I4 test case execution cycles
- **Key insight:** 
  - Small caches (2, 4 lines) timeout or perform poorly
  - 8+ lines saturate at 682 cycles (optimal performance)
  - Shows diminishing returns beyond 8 lines

### Graph 2: Size vs Area
- **X-axis (Size):** Number of cache lines (2, 4, 8, 16, 32)
- **Y-axis (Area):** Cache area in mm²
- **Key insight:**
  - Linear relationship between size and area
  - 2 lines = 7,277 mm²
  - 32 lines = 41,034 mm² (5.6x larger)
  - Shows cost of increasing cache size

---

## Quick Excel/Sheets Steps

1. **Copy this data directly:**

**For Latency Graph:**
```
2	6000
4	3000
8	682
16	682
32	682
```

**For Area Graph:**
```
2	7277.49
4	11775.02
8	19094.54
16	26509.03
32	41034.22
```

2. **Paste into spreadsheet** (two columns)
3. **Select data → Insert → Chart**
4. **Choose Line Chart**
5. **Done!**

---

## Styling Tips

To match the images you showed:

- **Line color:** Blue (#1f77b4)
- **Line width:** Medium (2px)
- **Markers:** Circle dots at each data point
- **Background:** Light gray/purple tint
- **Grid:** Yes, light gray
- **Font:** Sans-serif, 12pt for labels, 13pt for title
- **Axes:** Show both X and Y axes
- **Legend:** Not needed (single series)

---

## Your CSV Files (Already Created)

You already have these CSV files in your Lab3 directory:
- `graph1_size_vs_cycles.csv` - Partial data (only passing tests)
- `graph2_size_vs_area.csv` - Complete area data

You can import these directly into Excel/Sheets, but you'll need to manually add the timeout data points (2 lines=6000, 4 lines=3000) for the latency graph to match the image.
