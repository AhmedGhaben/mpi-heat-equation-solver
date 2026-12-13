#!/bin/bash
#SBATCH --job-name=heat_million
#SBATCH --nodes=3
#SBATCH --ntasks=12
#SBATCH --ntasks-per-node=4
#SBATCH --time=00:30:00
#SBATCH --output=heat_million_%j.out

set -euo pipefail
cd "${SLURM_SUBMIT_DIR:-$PWD}"

mpic++ -O2 mpi_heat_blocking.cpp -o mpi_heat_million
N=1000000
T=4e-10
repetitions=3
output="speedup_million_${SLURM_JOB_ID:-local}.csv"
printf 'N,p,variant,T,dt,steps,time_seconds\n' > "$output"
for p in $(seq 1 12); do
    for ((rep=1; rep<=repetitions; rep++)); do
        if ((rep % 2)); then variants=(2 3); else variants=(3 2); fi
        for v in "${variants[@]}"; do
            printf 'N=%s p=%s variant=%s repetition=%s\n' "$N" "$p" "$v" "$rep"
            mpiexec -np "$p" ./mpi_heat_million "$N" "$v" "$T" >> "$output"
        done
    done
done
printf 'Results: %s\n' "$output"
