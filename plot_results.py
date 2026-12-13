from pathlib import Path
import pandas as pd
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

ROOT = Path(__file__).resolve().parent
RESULTS = ROOT / "results"
G = ROOT / "graphs"
G.mkdir(exist_ok=True)
plt.rcParams.update({"figure.dpi": 150, "font.size": 11, "axes.spines.top": False,
                     "axes.spines.right": False, "axes.grid": True, "grid.alpha": 0.22,
                     "axes.axisbelow": True, "legend.frameon": False,
                     "lines.linewidth": 2.1, "lines.markersize": 5.5})

def chart(name, title, xlabel, ylabel, series, ideal=False, log=False):
    fig, ax = plt.subplots(figsize=(8, 4.8), layout="constrained")
    for label, x, y in series: ax.plot(x, y, "o-", label=label)
    if ideal:
        ps = sorted({v for _, xs, _ in series for v in xs})
        ax.plot(ps, ps, "--", color="0.5", label="Ideal")
    if log: ax.set_yscale("log")
    ax.set(title=title, xlabel=xlabel, ylabel=ylabel)
    ticks = sorted({v for _, xs, _ in series for v in xs})
    if len(ticks) <= 16: ax.set_xticks(ticks)
    if len(series) > 1 or ideal: ax.legend(fontsize=9)
    fig.savefig(G / name, dpi=180)
    fig.savefig(G / name.replace(".png", ".svg"), format="svg")
    plt.close(fig)

def grouped(df, group, x, y, labels=None):
    out=[]
    for key, part in df.sort_values(x).groupby(group, sort=True):
        label = labels.get(key, str(key)) if labels else str(key)
        out.append((label, part[x].tolist(), part[y].tolist()))
    return out

def add_speed(df, group_cols, time_col):
    df=df.copy()
    baselines=df[df.p == 1].set_index(group_cols)[time_col]
    keys=pd.MultiIndex.from_frame(df[group_cols])
    df["speedup"]=[baselines.loc[k]/t for k,t in zip(keys,df[time_col])]
    df["efficiency"]=df.speedup/df.p
    return df

# Latest one-million-point solver experiment: three repetitions per (p, variant).
d = pd.read_csv(RESULTS / "blocking/speedup_million_11788.csv")
med = d.groupby(["N", "variant", "p"], as_index=False).time_seconds.median()
a = add_speed(med, ["N", "variant"], "time_seconds")
a.to_csv(RESULTS / "blocking/million_summary.csv", index=False)
labels = {2: "Sequential wave (variant 2)", 3: "Odd/even exchange (variant 3)"}
chart("million_speedup.png", "Heat solver: 1,000,000 grid points", "MPI processes", "Speedup",
      grouped(a, "variant", "p", "speedup", labels), ideal=True)
chart("million_runtime.png", "Heat solver: fixed workload, 1,000 steps", "MPI processes", "Median runtime (s)",
      grouped(a, "variant", "p", "time_seconds", labels))
chart("million_efficiency.png", "Heat solver: parallel efficiency", "MPI processes", "Efficiency",
      grouped(a, "variant", "p", "efficiency", labels))

# Communication-only measurements: five repeats per (p, variant).
d = pd.read_csv(RESULTS / "blocking/communication_blocking_11711.csv")
d["us_per_exchange"] = d.time_seconds * 1e6 / d.iterations
comm = d.groupby(["p", "variant"], as_index=False).us_per_exchange.median()
comm.to_csv(RESULTS / "blocking/communication_summary.csv", index=False)
chart("halo_exchange.png", "MPI halo exchange: communication-only benchmark", "MPI processes", "Median time per exchange (µs)",
      grouped(comm, "variant", "p", "us_per_exchange", labels), log=True)
chart("halo_single_node.png", "MPI halo exchange: up to four processes", "MPI processes", "Median time per exchange (µs)",
      grouped(comm[comm.p <= 4], "variant", "p", "us_per_exchange", labels))

# Historical multi-grid solver measurements are retained separately from the newer runs.
hist = pd.concat([pd.read_csv(RESULTS / "combined/solver_small.csv"),
                  pd.read_csv(RESULTS / "combined/solver_large.csv")])
hist_med = hist.groupby(["N", "variant", "p"], as_index=False).time_s.median()
hist_speed = add_speed(hist_med, ["N", "variant"], "time_s")
hist_speed.to_csv(RESULTS / "combined/summary.csv", index=False)
v = hist_speed[hist_speed.variant == 3]
hist_labels = {n: f"N = {int(n):,}" for n in sorted(v.N.unique())}
chart("historical_scaling.png", "Heat solver: earlier multi-grid experiment (variant 3)", "MPI processes", "Speedup",
      grouped(v, "N", "p", "speedup", hist_labels), ideal=True)

# Small-grid numerical validation against the archived truncated Fourier reference.
val = pd.read_csv(RESULTS / "initial/part12.csv").sort_values("x")
fig, ax = plt.subplots(figsize=(8, 4.8), layout="constrained")
ax.plot(val.x, val.numerical, "o-", label="Finite difference")
ax.plot(val.x, val.exact, "--", label="Fourier series")
ax.set(title="Heat equation: numerical vs analytical solution at t = 0.1",
       xlabel="Position x", ylabel="Temperature")
ax.legend(fontsize=9)
fig.savefig(G / "numerical_validation.png", dpi=180)
fig.savefig(G / "numerical_validation.svg", format="svg")
plt.close(fig)

# Allocator-threshold experiment, separate from the solver scaling benchmarks.
alloc = pd.read_csv(RESULTS / "allocator/malloc_verify_11681.csv")
alloc_med = alloc.groupby(["mode", "p"], as_index=False).time_s.median()
alloc_speed = add_speed(alloc_med, ["mode"], "time_s")
alloc_speed.to_csv(RESULTS / "allocator/summary.csv", index=False)
alloc_labels = {"default": "Default allocator", "low64k": "64 KiB mmap threshold", "high1m": "1 MiB mmap threshold"}
chart("allocator_runtime.png", "Allocator sensitivity: 50,000-point heat solver", "MPI processes", "Median runtime (s)",
      grouped(alloc_speed, "mode", "p", "time_s", alloc_labels))
chart("allocator_speedup.png", "Allocator sensitivity: speedup relative to each baseline", "MPI processes", "Speedup",
      grouped(alloc_speed, "mode", "p", "speedup", alloc_labels), ideal=True)
print("Regenerated heat-equation benchmark summaries and all project graphs.")
