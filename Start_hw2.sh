#!/bin/bash
#SBATCH --job-name=HW2_heat
#SBATCH --nodes=3
#SBATCH --ntasks-per-node=4
#SBATCH --partition=academic
#SBATCH --comment="MPI heat equation homework 2"
#SBATCH --output=hw2_%j.out
#SBATCH --error=hw2_%j.err

# Only use the allocated 12 slots; do not oversubscribe the shared cluster.
# Check the current partition with 'sinfo' and change 'academic' if necessary.
# Submit from the directory containing mpi_heat.cpp:
#   sbatch Start_hw2.sh
set -euo pipefail
cd "${SLURM_SUBMIT_DIR:-$(pwd)}"
mkdir -p results

# If the cluster requires an MPI module, load it here before compiling.
# The MPI practice lecture shows 'module add centos/8/mpi/hpcx-v2.7.0'.
mpic++ -O2 -std=c++11 mpi_heat.cpp -o mpi_heat

echo "Part 1 and 2: 11 requested temperatures from 11 different ranks"
mpiexec -np 11 ./mpi_heat > results/part12.csv

REPEATS="${REPEATS:-3}"
COMM_ITERATIONS="${COMM_ITERATIONS:-5000}"
COMM_REPEATS="${COMM_REPEATS:-3}"

printf 'N,p,variant,T,dt,steps,time_s,repeat\n' > results/benchmark_raw.csv

# Fixed workload for each N, varying only p; T is reduced for large grids,
# as explicitly permitted in Task 2, Note 2.
# Each run keeps k*dt/h^2 <= 0.4.
CONFIGS=(
  '2000 0.001'
  '10000 0.0001'
  '50000 0.000001'
)

for config in "${CONFIGS[@]}"; do
    read -r N T <<< "$config"
    echo "Speedup benchmark N=$N T=$T"
    for p in {1..12}; do
        for ((rep=1; rep<=REPEATS; rep++)); do
            row=$(mpiexec -np "$p" ./mpi_heat "$N" 3 "$T")
            printf '%s,%d\n' "$row" "$rep" >> results/benchmark_raw.csv
        done
    done
done

# For Part 4: additional full-solver comparison for Variant 2 (Variant 3
# is already measured for the same N, p, and T in the loop above).
N=10000
T=0.0001
echo "Variant 2 vs Variant 3 full-solver comparison N=$N T=$T"
for p in {1..12}; do
    for ((rep=1; rep<=REPEATS; rep++)); do
        row=$(mpiexec -np "$p" ./mpi_heat "$N" 2 "$T")
        printf '%s,%d\n' "$row" "$rep" >> results/benchmark_raw.csv
    done
done

# Communication-only comparison makes the O(p) versus O(1) phase behavior
# easier to observe without the numerical computation dominating the times.
printf 'p,variant,iterations,time_s,repeat\n' > results/communication_raw.csv
for p in {2..12}; do
    for variant in 2 3; do
        for ((rep=1; rep<=COMM_REPEATS; rep++)); do
            row=$(mpiexec -np "$p" ./mpi_heat --comm-only "$variant" "$COMM_ITERATIONS")
            printf '%s,%d\n' "$row" "$rep" >> results/communication_raw.csv
        done
    done
done

echo 'All measurements finished. Copy results/*.csv to the local machine.'
echo 'Run: python3 make_report.py (requires matplotlib and reportlab)'
