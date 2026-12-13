#!/bin/bash
#SBATCH --job-name=HeatBigN
#SBATCH --nodes=3
#SBATCH --ntasks-per-node=4
#SBATCH --partition=academic
#SBATCH --comment="Homework 2 big-N variants comparison"
#SBATCH --output=bigN_%j.out
#SBATCH --error=bigN_%j.err

set -euo pipefail
cd "${SLURM_SUBMIT_DIR:-$(pwd)}"
mkdir -p results_big

# Leave your original source and executable untouched.
# The current code limits N to 50000, so raise the limit in a separate copy.
if ! grep -qF 'const int MAX_N = 50000;' mpi_heat.cpp; then
    echo 'Could not find MAX_N = 50000 in mpi_heat.cpp. Check the source.' >&2
    exit 1
fi
sed 's/const int MAX_N = 50000;/const int MAX_N = 1000000;/' \
    mpi_heat.cpp > mpi_heat_big.cpp
mpic++ -O2 -std=c++11 mpi_heat_big.cpp -o mpi_heat_big

# For each N: same ~250 time steps and stable r ~0.399.
# Physical final time must shrink as N increases, due to dt <= 0.4*h*h.
# These are performance workloads, NOT the T=0.1 assignment run.
CONFIGS=(
    '200000 2.4937749376870324e-09'
    '1000000 9.9750199500299252e-11'
)
REPEATS=3
COMM_ITERATIONS=5000

printf 'N,p,variant,T,dt,steps,time_s,repeat\n' > results_big/solver_raw.csv
printf 'p,variant,iterations,time_s,repeat\n' > results_big/communication_raw.csv
: > results_big/failures.log
: > results_big/mpi_errors.log

echo '===== Complete heat-equation solver: Variant 2 vs Variant 3 ====='
for config in "${CONFIGS[@]}"; do
    read -r N T <<< "$config"
    for p in {1..12}; do
        for variant in 2 3; do
            for ((rep=1; rep<=REPEATS; rep++)); do
                echo "N=$N, p=$p, variant=$variant, repeat=$rep"
                if row=$(mpiexec -np "$p" ./mpi_heat_big "$N" "$variant" "$T" \
                        2>> results_big/mpi_errors.log); then
                    printf '%s,%d\n' "$row" "$rep" >> results_big/solver_raw.csv
                    echo "  $row"
                else
                    echo "FAILED N=$N p=$p variant=$variant repeat=$rep" \
                        | tee -a results_big/failures.log
                fi
            done
        done
    done
done

echo '===== Communication-only test: both variants ====='
# This exchanges ONE double per neighbor, independent of grid size N.
for p in {2..12}; do
    for variant in 2 3; do
        for ((rep=1; rep<=REPEATS; rep++)); do
            echo "p=$p, variant=$variant, communication repeat=$rep"
            if row=$(mpiexec -np "$p" ./mpi_heat_big --comm-only "$variant" \
                    "$COMM_ITERATIONS" 2>> results_big/mpi_errors.log); then
                printf '%s,%d\n' "$row" "$rep" >> results_big/communication_raw.csv
                echo "  $row"
            else
                echo "FAILED communication p=$p variant=$variant repeat=$rep" \
                    | tee -a results_big/failures.log
            fi
        done
    done
done

echo '===== FINISHED ====='
echo 'Data files: results_big/solver_raw.csv, results_big/communication_raw.csv'
echo 'Copy results_big folder next to plot_bigN.py on your PC; run: py plot_bigN.py'
echo 'Any failures: results_big/failures.log'
