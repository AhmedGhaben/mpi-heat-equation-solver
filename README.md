# MPI heat equation: distributed stencil computation

An explicit finite-difference solver for the one-dimensional heat equation, with distributed domain decomposition, ghost-cell exchange, two blocking MPI communication schedules and a performance investigation of superlinear scaling.

## Numerical method

$$\frac{\partial u}{\partial t}=k\frac{\partial^2u}{\partial x^2},\quad 0<x<1.$$

The initial interior temperature is 1, the boundary values are fixed at zero, and $k=1$. The explicit stencil is

$$u_i^{n+1}=u_i^n+r(u_{i-1}^n-2u_i^n+u_{i+1}^n),\qquad r=\frac{k\Delta t}{h^2}.$$

For stability the scheme requires $r\leq 1/2$. Benchmark configurations choose time steps targeting $r\leq0.4$; the original 51-point demonstration uses $r=0.5$. Separate old and new arrays ensure the stencil reads the previous time step. A truncated analytical Fourier series provides a reference at selected points.

![Numerical and analytical solutions](graphs/numerical_validation.png)

The 51-point validation at time 0.1 has a maximum sampled absolute error of approximately 0.000885. This checks the small numerical example, not numerical equivalence across all large benchmark configurations.

## Distributed implementation

Each MPI rank stores a contiguous block of the grid plus two ghost cells, balanced by giving the first remainder ranks one extra point. At each step it exchanges the necessary neighboring boundary values, then updates its own grid points.

```text
Rank 0                   Rank 1                   Rank 2
[ghost | local | ghost] [ghost | local | ghost] [ghost | local | ghost]
              <-------->              <-------->
               halo exchange           halo exchange
```

The later implementation `mpi_heat_blocking.cpp` deliberately enforces receive-before-forward dependencies in variant 2, producing forward and backward waves with O(p) communication depth. Variant 3 exchanges disjoint odd/even neighboring pairs in a constant number of phases. These describe dependency depth, not a promise of constant measured runtime.

## One-million-point benchmark

![Measured speedup for the latest experiment](graphs/million_speedup.png)

The November 30 benchmark uses the same workload at every process count: one million grid points, physical time $4\times10^{-10}$, 1,000 steps. Each method and process count has three repetitions; medians are used and the variant order alternates.

| Schedule | 1 process | 12 processes | Speedup |
|---|---:|---:|---:|
| Sequential wave | 15.021 s | 1.106 s | 13.59× |
| Odd/even exchange | 15.019 s | 0.884 s | 16.98× |

![Median solver runtime](graphs/million_runtime.png)

The speedups above 12 are superlinear measured ratios. Memory hierarchy, allocation behavior and machine placement may affect the serial and parallel runtimes. The archived results do not prove the cause of the one-million-point result, and independent final-field equivalence checks for these configurations remain desirable.

## Communication-only comparison

![Time per halo exchange](graphs/halo_exchange.png)

Five repetitions of 10,000 exchanges per configuration isolate communication from stencil calculations. At 12 processes, the median time per exchange is 279.76 µs (variant 2) versus 115.71 µs (variant 3), a 2.42× ratio. A large increase at five processes is consistent with the allocated four-rank-per-node layout and inter-node communication, but actual placement was not logged in the supplied results.

![Single-node-range comparison](graphs/halo_single_node.png)

## Investigating allocator sensitivity

A separate five-repeat experiment at 50,000 points changes glibc's `MALLOC_MMAP_THRESHOLD_` while using the original solver and four allocated CPUs. It reveals a striking change in both baseline and scaling:

| Allocator setting | 1 process | 4 processes | Speedup |
|---|---:|---:|---:|
| Default | 2.768 s | 0.249 s | 11.12× |
| 64 KiB threshold | 2.768 s | 0.720 s | 3.84× |
| 1 MiB threshold | 0.885 s | 0.249 s | 3.56× |

![Allocator sensitivity of measured runtime](graphs/allocator_runtime.png)

Changing the allocator threshold changes the observed speedup substantially. This supports a memory-allocation-related explanation for the 50,000-point anomaly; it does not isolate a particular cache, TLB or page-mapping mechanism or prove that it explains the later million-point benchmark.

## Earlier scaling experiment

![Historical scaling across five grid sizes](graphs/historical_scaling.png)

Earlier tests cover 2,000 to 1,000,000 grid points using the older communication implementation. The simulation time is fixed within each grid size, but differs between sizes. These historical results are not pooled with the later explicitly serialized variant-2 measurements. Small workloads show how message latency and synchronization can dominate computation.

## Build and run

```bash
mpic++ -O2 -std=c++11 mpi_heat_blocking.cpp -o mpi_heat_blocking
mpiexec -np 4 ./mpi_heat_blocking 10000 3 0.0001
mpiexec -np 4 ./mpi_heat_blocking --comm-only 2 10000
mpiexec -np 11 ./mpi_heat_blocking
```

For the last command, exactly 11 ranks report distinct positions on the original 51-point grid. On a SLURM cluster, use `sbatch Run_Million_Speedup.sh` or `sbatch Run_Blocking_Comparison.sh`; adjust resource settings for your cluster. The older `mpi_heat.cpp` and `mpi_heat_big.cpp` are preserved for reproducing historical experiments. `Verify_Allocator_HW2.sh` and `Diagnose_Malloc_Threshold.sh` reproduce the allocator study using the historical source. Historical scripts retain their original job-specific conventions.

## Data provenance

- `results/initial/`: original 51-point validation and initial solver timings.
- `results/combined/`: job 11548, earlier multi-grid measurements. The original `part12.csv` has interleaved MPI output and a displaced header, so the validation figure uses the equivalent initial run with a parseable header, sorted by position.
- `results/blocking/`: jobs 11711 and 11788, explicit dependency-wave comparison and million-point scaling.
- `results/allocator/`: allocator sensitivity and diagnostic measurements, kept separate from scaling runs.
- `graphs/`: figures regenerated from the recorded data; ideal lines are theoretical references.

The only change to the newer solver source is correcting the help text to reflect its existing one-million-point grid limit. No numerical or communication logic was altered.
