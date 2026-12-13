#!/bin/bash
#SBATCH --job-name=Heat50kTest
#SBATCH --nodes=3
#SBATCH --ntasks-per-node=4
#SBATCH --partition=academic
#SBATCH --comment="MPI heat 50k test whithout shell loops"
#SBATCH --output=heat50k_%j.out
#SBATCH --error=heat50k_%j.error

cd "${SLURM_SUBMIT_DIR}"

mpic++ -O2 -std=c++11 mpi_heat.cpp -o mpi_heat || exit 1

echo "Testing N=50000, Variant 3, T=0.000001"
echo "Output: N,p,variant,T,dt,steps,time_s"

echo "========== 1 PROCESS =========="
mpiexec -np 1 ./mpi_heat 50000 3 0.000001
echo "Exit status: $?"

echo "========== 2 PROCESSES =========="
mpiexec -np 2 ./mpi_heat 50000 3 0.000001
echo "Exit status: $?"

echo "========== 3 PROCESSES =========="
mpiexec -np 3 ./mpi_heat 50000 3 0.000001
echo "Exit status: $?"

echo "========== 4 PROCESSES =========="
mpiexec -np 4 ./mpi_heat 50000 3 0.000001
echo "Exit status: $?"

echo "========== 5 PROCESSES =========="
mpiexec -np 5 ./mpi_heat 50000 3 0.000001
echo "Exit status: $?"

echo "========== 6 PROCESSES =========="
mpiexec -np 6 ./mpi_heat 50000 3 0.000001
echo "Exit status: $?"

echo "========== TEST FINISHED =========="