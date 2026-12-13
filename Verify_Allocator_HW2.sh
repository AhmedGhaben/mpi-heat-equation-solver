#!/bin/bash
#SBATCH --job-name=HW2_malloc_verify
#SBATCH --nodes=1
#SBATCH --ntasks-per-node=4
#SBATCH --partition=academic
#SBATCH --comment="Verify memory allocator effect on MPI heat speedup"
#SBATCH --output=malloc_verify_%j.out
#SBATCH --error=malloc_verify_%j.err

set -euo pipefail
cd "${SLURM_SUBMIT_DIR:-$(pwd)}"

N=50000
T=0.000001
VARIANT=3
OUT="malloc_verify_${SLURM_JOB_ID}.csv"

# Compile a separate executable; keep the existing mpi_heat binary unchanged.
mpic++ -O2 -std=c++11 mpi_heat.cpp -o mpi_heat_allocator_check

echo "Job: ${SLURM_JOB_ID}; node(s): ${SLURM_JOB_NODELIST}"
echo "glibc: $(getconf GNU_LIBC_VERSION || true)"
echo "N=${N}, T=${T}, Variant=${VARIANT}, 5 repetitions per setting"
echo "mode,N,p,repeat,time_s,dt,steps" > "$OUT"

# Reverse the process-count order on alternating repetitions to reduce order bias.
for rep in 1 2 3 4 5; do
    if (( rep % 2 == 1 )); then
        PROCS=(4 3 2 1)
    else
        PROCS=(1 2 3 4)
    fi

    for p in "${PROCS[@]}"; do
        for mode in default low64k high1m; do
            case "$mode" in
                default)
                    result=$(env -u MALLOC_MMAP_THRESHOLD_ mpiexec -np "$p" ./mpi_heat_allocator_check "$N" "$VARIANT" "$T")
                    ;;
                low64k)
                    result=$(env MALLOC_MMAP_THRESHOLD_=65536 mpiexec -np "$p" ./mpi_heat_allocator_check "$N" "$VARIANT" "$T")
                    ;;
                high1m)
                    result=$(env MALLOC_MMAP_THRESHOLD_=1048576 mpiexec -np "$p" ./mpi_heat_allocator_check "$N" "$VARIANT" "$T")
                    ;;
            esac

            # Expected program output: N,p,variant,T,dt,steps,time_s
            IFS=, read -r got_n got_p got_variant got_t got_dt got_steps got_seconds <<< "$result"
            if [[ "$got_n" != "$N" || "$got_p" != "$p" || "$got_variant" != "$VARIANT" || -z "${got_seconds:-}" ]]; then
                echo "Unexpected MPI output in mode=$mode p=$p: $result" >&2
                exit 1
            fi

            printf '%s,%s,%s,%s,%s,%s,%s\n' "$mode" "$N" "$p" "$rep" "$got_seconds" "$got_dt" "$got_steps" >> "$OUT"
            printf 'repeat=%s mode=%-7s p=%s time=%s s\n' "$rep" "$mode" "$p" "$got_seconds"
        done
    done
done

echo "DONE: $OUT"
echo "Expected measurement rows: 60 (plus header)"
wc -l "$OUT"
