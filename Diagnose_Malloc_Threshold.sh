#!/bin/bash
#SBATCH --job-name=HeatMallocTest
#SBATCH --nodes=1
#SBATCH --ntasks-per-node=4
#SBATCH --partition=academic
#SBATCH --comment="Investigate 128 KiB allocation threshold in MPI heat solver"
#SBATCH --output=malloc_probe_%j.out
#SBATCH --error=malloc_probe_%j.err

set -euo pipefail
cd "${SLURM_SUBMIT_DIR:-$(pwd)}"

# Keep the original mpi_heat executable and results unchanged.
mpic++ -O2 -std=c++11 mpi_heat.cpp -o mpi_heat_malloc_test

output="malloc_threshold_${SLURM_JOB_ID}.csv"
printf 'mode,N,p,repeat,time_s,dt,steps\n' > "$output"
echo "node=$(hostname) job=${SLURM_JOB_ID}"
echo "Testing whether changing glibc's mmap threshold changes the abrupt speedup."

for mode in default low_64KiB high_1MiB; do
    case "$mode" in
        default)    unset MALLOC_MMAP_THRESHOLD_ || true ;;
        low_64KiB)  export MALLOC_MMAP_THRESHOLD_=65536 ;;
        high_1MiB)  export MALLOC_MMAP_THRESHOLD_=1048576 ;;
    esac
    echo "mode=$mode MALLOC_MMAP_THRESHOLD_=${MALLOC_MMAP_THRESHOLD_:-unset}"
    # Verify that each launched MPI rank inherits the intended setting.
    seen=$(mpiexec -np 1 /usr/bin/env | grep '^MALLOC_MMAP_THRESHOLD_=' || true)
    echo "MPI-rank environment: ${seen:-unset}"
    if [[ "$mode" != default && "$seen" != "MALLOC_MMAP_THRESHOLD_=${MALLOC_MMAP_THRESHOLD_}" ]]; then
        echo "MPI did not propagate MALLOC_MMAP_THRESHOLD_; stopping." >&2
        exit 1
    fi
    for N in 48000 49120 49180 50000; do
        for p in 3 4; do
            for rep in 1 2 3; do
                row=$(mpiexec -np "$p" ./mpi_heat_malloc_test "$N" 3 0.000001)
                IFS=',' read -r gotN gotP variant T dt steps seconds <<< "$row"
                if [[ "$gotN" != "$N" || "$gotP" != "$p" || "$variant" != 3 ]]; then
                    echo "Unexpected solver output: $row" >&2
                    exit 1
                fi
                printf '%s,%s,%s,%s,%s,%s,%s\n' "$mode" "$N" "$p" "$rep" "$seconds" "$dt" "$steps" >> "$output"
            done
        done
    done
done

echo "Finished: $output"
echo "Rows (including header): $(wc -l < "$output") (expected 73)"
