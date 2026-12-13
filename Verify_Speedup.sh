#!/bin/bash
#SBATCH --job-name=VerifySpeedup
#SBATCH --partition=academic
#SBATCH --nodes=1
#SBATCH --ntasks-per-node=4
#SBATCH --output=verify_%j.out
#SBATCH --error=verify_%j.err

set -euo pipefail

cd "${SLURM_SUBMIT_DIR:-$PWD}"

EXE=combined_run_11548/mpi_heat_all

echo "Node: $(hostname)"
lscpu | grep -E 'Model name|L1d cache|L2 cache|L3 cache'

for rep in 1 2 3; do
    for p in 1 2 4; do
        echo "Repeat=$rep Processes=$p"

        mpiexec -np "$p" \
            --map-by core \
            --bind-to core \
            --report-bindings \
            "$EXE" 50000 2 0.000001
    done
done

