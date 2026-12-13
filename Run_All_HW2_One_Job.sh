#!/bin/bash
#SBATCH --job-name=HW2_AllSizes
#SBATCH --nodes=3
#SBATCH --ntasks-per-node=4
#SBATCH --partition=academic
#SBATCH --comment="MPI heat all grid sizes and both communication variants"
#SBATCH --output=combined_%j.out
#SBATCH --error=combined_%j.err

# ONE batch job produces every CSV expected by plot_combined_hw2.py.
# Original mpi_heat.cpp and existing results/ and results_big/ are NOT modified.
set -euo pipefail

cd "${SLURM_SUBMIT_DIR:-$PWD}"
JOB_ID="${SLURM_JOB_ID:-manual}"
OUT="combined_run_${JOB_ID}"
mkdir -p "$OUT/results" "$OUT/results_big"
: > "$OUT/failures.log"

# Use exactly the same compiled program for all five N values.
# The original source has MAX_N=50000; change that limit only in a COPY.
SOURCE=mpi_heat.cpp
SOURCE_COPY="$OUT/mpi_heat_all.cpp"
EXECUTABLE="$OUT/mpi_heat_all"
if [[ ! -f "$SOURCE" ]]; then
    echo "ERROR: $SOURCE not found in $(pwd)" >&2
    exit 1
fi
sed -E 's/const int MAX_N = [0-9]+;/const int MAX_N = 1000000;/' \
    "$SOURCE" > "$SOURCE_COPY"
if ! grep -qF 'const int MAX_N = 1000000;' "$SOURCE_COPY"; then
    echo 'ERROR: MAX_N definition not found; source layout may have changed.' >&2
    exit 1
fi
mpic++ -O2 -std=c++11 "$SOURCE_COPY" -o "$EXECUTABLE"

echo "Job ID: $JOB_ID"
echo "Output folder: $OUT"
echo "Source: $SOURCE (unchanged); one executable: $EXECUTABLE"
echo 'Grid sizes: 2000, 10000, 50000, 200000, 1000000'
echo 'Processes: 1..12; Variants: 2 (O(p)) and 3 (O(1))'

# Part 1 & 2: original prescribed 51 points / T=0.1 / 11 different ranks.
mpiexec -np 11 "$EXECUTABLE" > "$OUT/results/part12.csv"

REPEATS=3
COMM_REPEATS=3
COMM_ITERATIONS=5000

printf 'N,p,variant,T,dt,steps,time_s,repeat\n' > "$OUT/results/benchmark_raw.csv"
printf 'N,p,variant,T,dt,steps,time_s,repeat\n' > "$OUT/results_big/solver_raw.csv"
printf 'p,variant,iterations,time_s,repeat\n' > "$OUT/results/communication_raw.csv"
printf 'p,variant,iterations,time_s,repeat\n' > "$OUT/results_big/communication_raw.csv"

# For EACH N the physical simulation time T is fixed across process counts
# and communication variants. The first three are the original workloads.
# The last two use ~250 numerical time steps and satisfy r <= 0.4.
CONFIGS=(
    '2000 0.001 results/benchmark_raw.csv'
    '10000 0.0001 results/benchmark_raw.csv'
    '50000 0.000001 results/benchmark_raw.csv'
    '200000 2.4937749376870324e-09 results_big/solver_raw.csv'
    '1000000 9.9750199500299252e-11 results_big/solver_raw.csv'
)

FAILED=0
for config in "${CONFIGS[@]}"; do
    read -r N T TARGET <<< "$config"
    echo "===== SOLVER: N=$N, T=$T ====="
    for p in {1..12}; do
        for ((rep=1; rep<=REPEATS; rep++)); do
            # Alternate the variant order to reduce systematic order bias.
            if (( rep % 2 == 1 )); then
                variants=(2 3)
            else
                variants=(3 2)
            fi
            for variant in "${variants[@]}"; do
                echo "N=$N p=$p variant=$variant repeat=$rep"
                if row=$(mpiexec -np "$p" "$EXECUTABLE" "$N" "$variant" "$T" \
                         2>> "$OUT/failures.log"); then
                    printf '%s,%d\n' "$row" "$rep" >> "$OUT/$TARGET"
                else
                    printf 'FAILED solver N=%s p=%s variant=%s repeat=%s\n' \
                        "$N" "$p" "$variant" "$rep" | tee -a "$OUT/failures.log"
                    FAILED=$((FAILED + 1))
                fi
            done
        done
    done
done

# Two consecutive passes of the same communication-only experiment.
# Both use one double per neighboring message, 5000 exchanges, 3 repeats.
# These separate passes fill the two CSVs expected by the plotting script.
# Their distinction is PASS A vs PASS B, not grid size (N is irrelevant here).
for target in 'results/communication_raw.csv' 'results_big/communication_raw.csv'; do
    echo "===== COMMUNICATION: $target ====="
    for p in {2..12}; do
        for ((rep=1; rep<=COMM_REPEATS; rep++)); do
            if (( rep % 2 == 1 )); then
                variants=(2 3)
            else
                variants=(3 2)
            fi
            for variant in "${variants[@]}"; do
                echo "comm p=$p variant=$variant repeat=$rep"
                if row=$(mpiexec -np "$p" "$EXECUTABLE" --comm-only \
                         "$variant" "$COMM_ITERATIONS" 2>> "$OUT/failures.log"); then
                    printf '%s,%d\n' "$row" "$rep" >> "$OUT/$target"
                else
                    printf 'FAILED comm p=%s variant=%s repeat=%s file=%s\n' \
                        "$p" "$variant" "$rep" "$target" | tee -a "$OUT/failures.log"
                    FAILED=$((FAILED + 1))
                fi
            done
        done
    done
done

# Package both results folders so extracting the archive beside
# plot_combined_hw2.py gives exactly the required folder structure.
tar -czf "${OUT}.tar.gz" -C "$OUT" results results_big

echo '===== FINISHED ====='
echo "Solver rows, small N: $(($(wc -l < "$OUT/results/benchmark_raw.csv") - 1)) (expected 216)"
echo "Solver rows, large N: $(($(wc -l < "$OUT/results_big/solver_raw.csv") - 1)) (expected 144)"
echo "Communication rows, pass A: $(($(wc -l < "$OUT/results/communication_raw.csv") - 1)) (expected 66)"
echo "Communication rows, pass B: $(($(wc -l < "$OUT/results_big/communication_raw.csv") - 1)) (expected 66)"
echo "Download archive: ${OUT}.tar.gz"
echo "Failures: $FAILED (inspect $OUT/failures.log)"
if (( FAILED > 0 )); then
    exit 1
fi
