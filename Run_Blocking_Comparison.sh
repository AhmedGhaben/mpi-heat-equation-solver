#!/bin/bash
#SBATCH --job-name=heat_blocking
#SBATCH --nodes=3
#SBATCH --ntasks=12
#SBATCH --ntasks-per-node=4
#SBATCH --time=00:10:00
#SBATCH --output=heat_blocking_%j.out

set -euo pipefail
cd "${SLURM_SUBMIT_DIR:-$PWD}"

mpic++ -O2 mpi_heat_blocking.cpp -o mpi_heat_blocking
iterations=10000
repetitions=5
output="communication_blocking_${SLURM_JOB_ID:-local}.csv"
printf 'p,variant,iterations,time_seconds\n' > "$output"
for p in 1 2 3 4 5 6 7 8 12; do
    for ((rep=1; rep<=repetitions; rep++)); do
        # Alternate order to reduce systematic run-order bias.
        if ((rep % 2)); then variants=(2 3); else variants=(3 2); fi
        for v in "${variants[@]}"; do
            mpiexec -np "$p" ./mpi_heat_blocking --comm-only "$v" "$iterations" >> "$output"
        done
    done
done
printf 'Results: %s\n' "$output"
