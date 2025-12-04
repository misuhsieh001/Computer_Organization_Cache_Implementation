#!/bin/bash

# Script to test different cache sizes and collect data for report

echo "======================================================================"
echo "Testing Different Cache Sizes - Data Collection for Report"
echo "======================================================================"
echo ""

# Array of different cache sizes to test (number of sets)
CACHE_SIZES=(1 2 4 8 16)

# Output file for results
RESULTS_FILE="cache_size_results.txt"
rm -f $RESULTS_FILE

echo "Cache Size Analysis Results" > $RESULTS_FILE
echo "Generated: $(date)" >> $RESULTS_FILE
echo "=====================================================================" >> $RESULTS_FILE
echo "" >> $RESULTS_FILE

# Backup original cache.v
cp code/src/cache.v code/src/cache.v.backup

for SIZE in "${CACHE_SIZES[@]}"
do
    echo ""
    echo "======================================================================"
    echo "Testing Cache with NUM_SETS = $SIZE (2-way, total $(($SIZE * 2)) blocks)"
    echo "======================================================================"
    
    # Modify NUM_SETS in cache.v
    sed -i "s/localparam NUM_SETS = [0-9]*;/localparam NUM_SETS = $SIZE;/" code/src/cache.v
    
    # Also need to update TAG_W and INDEX_W based on NUM_SETS
    # For NUM_SETS: 1->0 bits, 2->1 bit, 4->2 bits, 8->3 bits, 16->4 bits
    if [ $SIZE -eq 1 ]; then
        INDEX_W=0
        TAG_W=28
    elif [ $SIZE -eq 2 ]; then
        INDEX_W=1
        TAG_W=27
    elif [ $SIZE -eq 4 ]; then
        INDEX_W=2
        TAG_W=26
    elif [ $SIZE -eq 8 ]; then
        INDEX_W=3
        TAG_W=25
    elif [ $SIZE -eq 16 ]; then
        INDEX_W=4
        TAG_W=24
    fi
    
    sed -i "s/localparam TAG_W = [0-9]*;/localparam TAG_W = $TAG_W;/" code/src/cache.v
    sed -i "s/localparam INDEX_W = [0-9]*;/localparam INDEX_W = $INDEX_W;/" code/src/cache.v
    
    echo "Configuration: NUM_SETS=$SIZE, INDEX_W=$INDEX_W, TAG_W=$TAG_W"
    echo ""
    
    # Record configuration in results file
    echo "=====================================================================" >> $RESULTS_FILE
    echo "Cache Size: $SIZE sets (2-way) = $(($SIZE * 2)) total cache lines" >> $RESULTS_FILE
    echo "Configuration: TAG_W=$TAG_W, INDEX_W=$INDEX_W, BOFF_W=2" >> $RESULTS_FILE
    echo "=====================================================================" >> $RESULTS_FILE
    echo "" >> $RESULTS_FILE
    
    # Run simulation
    echo "Running simulation..."
    timeout 120 make run 2>&1 | tee temp_output.txt
    
    # Extract test results
    echo "--- Test Results ---" >> $RESULTS_FILE
    grep -E "(Passed|PASS|cycle|FAIL)" log/output_*.txt >> $RESULTS_FILE 2>/dev/null
    echo "" >> $RESULTS_FILE
    
    # Extract I4 cycles specifically
    I4_CYCLES=$(grep "Total execution cycle" log/output_4.txt 2>/dev/null | awk '{print $5}')
    if [ ! -z "$I4_CYCLES" ]; then
        echo "I4 Execution Cycles: $I4_CYCLES" >> $RESULTS_FILE
    else
        echo "I4 Execution Cycles: FAILED or TIMEOUT" >> $RESULTS_FILE
    fi
    echo "" >> $RESULTS_FILE
    
    # Run synthesis and get area
    echo "Running synthesis..."
    python3 parse.py > temp_synth.txt 2>&1
    
    echo "--- Synthesis Results ---" >> $RESULTS_FILE
    cat temp_synth.txt >> $RESULTS_FILE
    echo "" >> $RESULTS_FILE
    
    # Extract key metrics
    CACHE_AREA=$(grep "Cache:" temp_synth.txt | awk '{print $2}')
    LATCHES=$(grep "Latch inferred count" temp_synth.txt | tail -1 | awk '{print $5}')
    
    echo "Summary for Cache Size $SIZE:" | tee -a $RESULTS_FILE
    echo "  - Total Cache Lines: $(($SIZE * 2))" | tee -a $RESULTS_FILE
    echo "  - I4 Cycles: ${I4_CYCLES:-FAILED}" | tee -a $RESULTS_FILE
    echo "  - Cache Area: ${CACHE_AREA} mm²" | tee -a $RESULTS_FILE
    echo "  - Latches Inferred: ${LATCHES}" | tee -a $RESULTS_FILE
    echo "" | tee -a $RESULTS_FILE
    
    # Clean up temp files
    rm -f temp_output.txt temp_synth.txt
    
    sleep 2
done

# Restore original cache.v
mv code/src/cache.v.backup code/src/cache.v

echo ""
echo "======================================================================"
echo "Testing Complete!"
echo "======================================================================"
echo "Results saved to: $RESULTS_FILE"
echo ""
echo "Summary Table:"
echo "======================================================================"
echo "Sets | Total Lines | I4 Cycles | Cache Area (mm²) | Latches"
echo "======================================================================"

# Parse and display summary table
grep -A 4 "Summary for Cache Size" $RESULTS_FILE | grep -E "(Total Cache|I4 Cycles|Cache Area|Latches)" | \
    paste - - - - | \
    awk -F'|' '{
        gsub(/.*: /, "", $1); 
        gsub(/.*: /, "", $2); 
        gsub(/.*: /, "", $3); 
        gsub(/.*: /, "", $4);
        gsub(/ mm²/, "", $3);
        printf "%-4s | %-11s | %-9s | %-16s | %-7s\n", 
            NR*2-1, $1, $2, $3, $4
    }'

echo "======================================================================"
echo ""
echo "Next Steps:"
echo "1. Review the detailed results in: $RESULTS_FILE"
echo "2. Create graphs from the data"
echo "3. Take screenshots of synthesis output showing 0 latches"
echo "4. Include test PASS screenshots in your report"
