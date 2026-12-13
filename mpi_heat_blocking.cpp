
#include <mpi.h>
#include <cmath>
#include <cstdlib>
#include <iomanip>
#include <iostream>
#include <limits>
#include <string>
#include <vector>

using namespace std;

const double L = 1.0;
const double K = 1.0;
const double U0 = 1.0;
const double PI = 3.14159265358979323846;
const int MAX_N = 1000000;
const int EXACT_TERMS = 1000;

const int TAG_LEFT = 10;
const int TAG_RIGHT = 20;

void decompose(int N, int size, int rank, int &local_n, int &start) {
    int base = N / size;
    int remainder = N % size;

    local_n = base;
    if (rank < remainder) {
        local_n++;
    }

    start = rank * base;
    if (rank < remainder) {
        start += rank;
    } else {
        start += remainder;
    }
}

void initialize(vector<double> &u, int local_n, int start, int N) {
    for (int i = 1; i <= local_n; i++) {
        int global_i = start + i - 1;
        if (global_i == 0 || global_i == N - 1) {
            u[i] = 0.0;
        } else {
            u[i] = U0;
        }
    }
}

// Variant 2: O(p) communication phases, even with buffered MPI_Send.
void exchange_variant2(vector<double> &u, int local_n, int rank, int size) {
    MPI_Status status;

    // Forward wave: rank 0 -> rank 1 -> ... -> rank size-1.
    // Each intermediate rank must receive before sending onward.
    if (rank > 0) {
        MPI_Recv(&u[0], 1, MPI_DOUBLE,
                 rank - 1, TAG_RIGHT, MPI_COMM_WORLD, &status);
    }

    if (rank < size - 1) {
        MPI_Send(&u[local_n], 1, MPI_DOUBLE,
                 rank + 1, TAG_RIGHT, MPI_COMM_WORLD);
    }

    // Backward wave: rank size-1 -> ... -> rank 1 -> rank 0.
    if (rank < size - 1) {
        MPI_Recv(&u[local_n + 1], 1, MPI_DOUBLE,
                 rank + 1, TAG_LEFT, MPI_COMM_WORLD, &status);
    }

    if (rank > 0) {
        MPI_Send(&u[1], 1, MPI_DOUBLE,
                 rank - 1, TAG_LEFT, MPI_COMM_WORLD);
    }
}

// Variant 3: O(1) communication phases
void exchange_variant3(vector<double> &u, int local_n, int rank, int size) {
    MPI_Status status;

    if (rank % 2 != 0) {
        // Odd rank
        if (rank > 0) {
            MPI_Send(&u[1], 1, MPI_DOUBLE,
                     rank - 1, TAG_LEFT, MPI_COMM_WORLD);

            MPI_Recv(&u[0], 1, MPI_DOUBLE,
                     rank - 1, TAG_RIGHT, MPI_COMM_WORLD, &status);
        }

        if (rank < size - 1) {
            MPI_Recv(&u[local_n + 1], 1, MPI_DOUBLE,
                     rank + 1, TAG_LEFT, MPI_COMM_WORLD, &status);

            MPI_Send(&u[local_n], 1, MPI_DOUBLE,
                     rank + 1, TAG_RIGHT, MPI_COMM_WORLD);
        }
    } else {
        // Even rank
        if (rank < size - 1) {
            MPI_Recv(&u[local_n + 1], 1, MPI_DOUBLE,
                     rank + 1, TAG_LEFT, MPI_COMM_WORLD, &status);

            MPI_Send(&u[local_n], 1, MPI_DOUBLE,
                     rank + 1, TAG_RIGHT, MPI_COMM_WORLD);
        }

        if (rank > 0) {
            MPI_Send(&u[1], 1, MPI_DOUBLE,
                     rank - 1, TAG_LEFT, MPI_COMM_WORLD);

            MPI_Recv(&u[0], 1, MPI_DOUBLE,
                     rank - 1, TAG_RIGHT, MPI_COMM_WORLD, &status);
        }
    }
}

void exchange(vector<double> &u, int local_n, int rank,
              int size, int variant) {
    if (variant == 2) {
        exchange_variant2(u, local_n, rank, size);
    } else {
        exchange_variant3(u, local_n, rank, size);
    }
}

void solve(vector<double> &u, vector<double> &u_new,
           int N, int local_n, int start, int rank, int size,
           int variant, double dt, int steps) {

    double h = L / (N - 1);
    double r = K * dt / (h * h);

    for (int step = 0; step < steps; step++) {
        exchange(u, local_n, rank, size, variant);

        for (int i = 1; i <= local_n; i++) {
            int global_i = start + i - 1;

            if (global_i == 0 || global_i == N - 1) {
                u_new[i] = 0.0;
            } else {
                u_new[i] = u[i] + r *
                    (u[i + 1] - 2.0 * u[i] + u[i - 1]);
            }
        }

        for (int i = 1; i <= local_n; i++) {
            u[i] = u_new[i];
        }
    }
}

double exact_solution(double x, double t) {
    if (x == 0.0 || x == L) return 0.0;

    double sum = 0.0;

    for (int m = 0; m < EXACT_TERMS; m++) {
        int q = 2 * m + 1;
        double exponent = -K * PI * PI * q * q * t / (L * L);
        sum += exp(exponent) * sin(PI * q * x / L) / q;
    }

    return 4.0 * U0 * sum / PI;
}

// Original assignment mode: exactly 11 ranks
void print_part12(const vector<double> &u, int local_n, int start,
                  int N, int rank, int size, double T) {

    if (rank == 0) {
        cout << "rank,x,numerical,exact,abs_error\n" << flush;
    }

    MPI_Barrier(MPI_COMM_WORLD);

    for (int r = 0; r < size; r++) {
        if (rank == r) {
            int global_i = 5 * rank;
            int local_i = global_i - start + 1;

            if (local_i >= 1 && local_i <= local_n) {
                double x = global_i * (L / (N - 1));
                double exact = exact_solution(x, T);
                double error = fabs(u[local_i] - exact);

                cout << rank << "," << fixed << setprecision(10)
                     << x << "," << u[local_i] << "," << exact
                     << "," << error << "\n" << flush;
            } else {
                cerr << "ERROR: rank " << rank
                     << " does not own sample " << global_i << "\n";
            }
        }

        MPI_Barrier(MPI_COMM_WORLD);
    }
}

int main(int argc, char *argv[]) {
    MPI_Init(&argc, &argv);

    int rank, size;
    MPI_Comm_rank(MPI_COMM_WORLD, &rank);
    MPI_Comm_size(MPI_COMM_WORLD, &size);

    bool part12 = (argc == 1);
    bool comm_only = (argc > 1 && argv[1][0] == '-');

    int N = 51;
    int variant = 3;
    double T = 0.1;
    int steps = 500;
    int iterations = 0;
    double dt = 0.0002;
    bool valid = true;

    if (comm_only) {
        if (argc != 4 || string(argv[1]) != "--comm-only") {
            valid = false;
        } else {
            variant = atoi(argv[2]);
            iterations = atoi(argv[3]);

            if (variant != 2 && variant != 3) valid = false;
            if (iterations <= 0) valid = false;
        }
    } else if (!part12) {
        if (argc != 4) {
            valid = false;
        } else {
            N = atoi(argv[1]);
            variant = atoi(argv[2]);
            T = atof(argv[3]);

            if (N < 3 || N > MAX_N || size > N) valid = false;
            if (variant != 2 && variant != 3) valid = false;
            if (!isfinite(T) || T <= 0.0) valid = false;

            if (valid) {
                double h = L / (N - 1);
                double dt_limit = 0.4 * h * h / K;
                double needed = ceil(T / dt_limit);

                if (!isfinite(needed) ||
                    needed > numeric_limits<int>::max()) {
                    valid = false;
                } else {
                    steps = static_cast<int>(needed);
                    if (steps < 1) steps = 1;
                    dt = T / steps;
                }
            }
        }
    } else if (size != 11) {
        valid = false;
    }

    if (size > N) valid = false;

    if (!valid) {
        if (rank == 0) {
            cerr << "Usage (exactly 11 ranks): mpiexec -np 11 ./mpi_heat\n"
                 << "Benchmark: mpiexec -np P ./mpi_heat N {2|3} T\n"
                 << "Communication only: mpiexec -np P ./mpi_heat --comm-only {2|3} ITERATIONS\n"
                 << "Constraints: 3 <= N <= 1000000, P <= N, T > 0\n";
        }

        MPI_Finalize();
        return 1;
    }

    int local_n, start;
    decompose(N, size, rank, local_n, start);

    vector<double> u(local_n + 2, 0.0);
    vector<double> u_new(local_n + 2, 0.0);

    initialize(u, local_n, start, N);

    MPI_Barrier(MPI_COMM_WORLD);
    double begin = MPI_Wtime();

    if (comm_only) {
        for (int i = 0; i < iterations; i++) {
            exchange(u, local_n, rank, size, variant);
        }
    } else {
        solve(u, u_new, N, local_n, start, rank, size,
              variant, dt, steps);
    }

    MPI_Barrier(MPI_COMM_WORLD);
    double elapsed = MPI_Wtime() - begin;

    if (comm_only) {
        if (rank == 0) {
            cout << size << "," << variant << "," << iterations
                 << "," << fixed << setprecision(9)
                 << elapsed << "\n";
        }
    } else if (part12) {
        print_part12(u, local_n, start, N, rank, size, T);
    } else if (N == 51) {
        // Clearly labeled output for 51-point demonstrations
        if (rank == 0) {
            cout << "\n=== MPI HEAT EQUATION ===\n";
            cout << "Grid points (N):          " << N << "\n";
            cout << "MPI processes (p):        " << size << "\n";
            cout << "Communication variant:   " << variant << "\n";
            cout << "Final physical time (T): " << T << "\n";
            cout << "Time step (dt):          " << dt << "\n";
            cout << "Number of iterations:    " << steps << "\n";
            cout << "Execution time:          " << fixed
                 << setprecision(9) << elapsed << " seconds\n\n";

            cout << "Rank    x      Numerical        Exact          Abs. error\n";
            cout << "-----------------------------------------------------------\n";
            cout << flush;
        }

        MPI_Barrier(MPI_COMM_WORLD);

        for (int r = 0; r < size; r++) {
            if (rank == r) {
                for (int j = 0; j <= 10; j++) {
                    int global_i = 5 * j;

                    if (global_i >= start &&
                        global_i < start + local_n) {

                        int local_i = global_i - start + 1;
                        double x = global_i * (L / (N - 1));
                        double exact = exact_solution(x, T);
                        double error = fabs(u[local_i] - exact);

                        cout << setw(4) << rank
                             << setw(8) << fixed << setprecision(1) << x
                             << setw(16) << setprecision(9) << u[local_i]
                             << setw(16) << exact
                             << setw(16) << error
                             << "\n" << flush;
                    }
                }
            }

            MPI_Barrier(MPI_COMM_WORLD);
        }
    } else if (rank == 0) {
        // Original CSV output for large performance benchmarks
        cout << N << "," << size << "," << variant << ","
             << setprecision(12) << T << "," << dt << ","
             << steps << "," << fixed << setprecision(9)
             << elapsed << "\n";
    }

    MPI_Finalize();
    return 0;
}
