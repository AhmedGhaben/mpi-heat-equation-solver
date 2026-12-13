#!/bin/bash
#SBATCH --job-name=SuperlinearDiag
#SBATCH --nodes=1
#SBATCH --ntasks-per-node=4
#SBATCH --cpus-per-task=1
#SBATCH --partition=academic
#SBATCH --comment="Investigate repeatable MPI superlinear speedup on one node"
#SBATCH --output=superlinear_%j.out
#SBATCH --error=superlinear_%j.err

set -euo pipefail
cd "${SLURM_SUBMIT_DIR:-$PWD}"

OUT="superlinear_check_${SLURM_JOB_ID:-manual}"
mkdir -p "$OUT"
EXEC="$OUT/mpi_heat_diag"
DATA="$OUT/timings.csv"
HARDWARE="$OUT/hardware.txt"

# Compile the SAME source and optimization as the homework, without changing it.
mpic++ -O2 -std=c++11 mpi_heat.cpp -o "$EXEC"

# Capture the actual hardware of this allocated node, not the login node.
{
    echo "JOB_ID=${SLURM_JOB_ID:-manual}"
    echo "NODE=$(hostname)"
    echo "DATE=$(date -Is)"
    echo "SLURM_JOB_NODELIST=${SLURM_JOB_NODELIST:-unknown}"
    echo "===== CPU topology and caches ====="
    lscpu | grep -Ei 'Model name|CPU\(s\)|Socket\(s\)|Core\(s\) per socket|Thread\(s\) per core|L1d cache|L2 cache|L3 cache|NUMA' || true
    echo "===== CPU / socket / core map ====="
    lscpu -e=CPU,CORE,SOCKET,NODE || true
    echo "===== CPU 0 cache instances ====="
    for d in /sys/devices/system/cpu/cpu0/cache/index*; do
        [ -d "$d" ] || continue
        echo "Level $(cat "$d/level"), type $(cat "$d/type"), size $(cat "$d/size"), shared CPUs $(cat "$d/shared_cpu_list")"
    done
    echo "===== MPI rank placement (p=1) ====="
    mpiexec -np 1 sh -c 'echo "rank=${OMPI_COMM_WORLD_RANK:-${PMI_RANK:-?}} hostname=$(hostname)"; grep Cpus_allowed_list /proc/self/status'
    echo "===== MPI rank placement (p=3) ====="
    mpiexec -np 3 sh -c 'echo "rank=${OMPI_COMM_WORLD_RANK:-${PMI_RANK:-?}} hostname=$(hostname)"; grep Cpus_allowed_list /proc/self/status'
    echo "===== MPI rank placement (p=4) ====="
    mpiexec -np 4 sh -c 'echo "rank=${OMPI_COMM_WORLD_RANK:-${PMI_RANK:-?}} hostname=$(hostname)"; grep Cpus_allowed_list /proc/self/status'
} > "$HARDWARE" 2>&1

echo "Single-node diagnostic job: ${SLURM_JOB_ID:-manual}"
echo "Hardware and rank placement saved to: $HARDWARE"
echo "Timings saved to: $DATA"

printf 'N,p,variant,T,dt,steps,time_s,repeat\n' > "$DATA"

# Warm up the executable once. Not included in the CSV.
mpiexec -np 4 "$EXEC" 50000 3 0.000001 > /dev/null

# Use the same T for every p within each N. The program selects stable dt.
# The 40k, 48k, 50k sweep helps test whether the unusual effect occurs
# only near a particular per-process working-set size.
for N in 40000 48000 50000; do
    echo "===== GRID N=$N ====="
    for rep in 1 2 3 4 5; do
        # Alternate order to reduce warm-up / temperature / load ordering bias.
        if (( rep % 2 == 1 )); then
            processes=(4 1 3 2)
        else
            processes=(2 3 1 4)
        fi
        for p in "${processes[@]}"; do
            row=$(mpiexec -np "$p" "$EXEC" "$N" 3 0.000001)
            printf '%s,%d\n' "$row" "$rep" | tee -a "$DATA"
        done
    done
done

echo '===== FINISHED ====='
echo "Measurements: $(($(wc -l < "$DATA") - 1)) (expected 60)"
echo "Copy these files for analysis: $DATA and $HARDWARE"
