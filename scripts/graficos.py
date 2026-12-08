# -*- coding: utf-8 -*-
import csv
import json
import os
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

APPS = ["cpu-bound", "io-bound", "memory-bound"]
CONFIGURATIONS = ["hpa-a", "hpa-b", "vpa-off", "vpa-auto"]
BLACK, GRAY = "#111111", "#777777"
OUTPUT_DIR = "results/graficos"


def read_metrics_csv(path):
    rows = list(csv.DictReader(open(path)))
    start = int(rows[0]["timestamp"])
    minutes = [(int(r["timestamp"]) - start) / 60 for r in rows]
    replicas = [int(r["ready_replicas"] or 0) for r in rows]
    cpu_milicores = [float(r["cpu_total_milicores"] or 0) for r in rows]
    mem_mebibytes = [float(r["mem_total_Mi"] or 0) for r in rows]
    return minutes, replicas, cpu_milicores, mem_mebibytes


def read_k6_summary(path):
    metrics = json.load(open(path))["metrics"]
    return metrics["http_reqs"]["rate"], metrics["http_req_duration"]["p(95)"]


def to_milicores(value):
    value = value.strip()
    return float(value[:-1]) if value.endswith("m") else float(value) * 1000


def style_axis(ax):
    ax.grid(alpha=0.3, lw=0.4)
    ax.spines[["top", "right"]].set_visible(False)


def label_line_end(ax, text, x, y, color, above):
    ax.annotate(text, (x, y), color=color, fontsize=9, ha="right",
                xytext=(0, 6 if above else -12), textcoords="offset points")


def plot_hpa_replicas_and_cpu():
    fig, axs = plt.subplots(2, 3, figsize=(12, 6), sharex="col")
    for col, app in enumerate(APPS):
        for policy, color, dashes in (("a", BLACK, "-"), ("b", GRAY, "--")):
            minutes, replicas, cpu, _ = read_metrics_csv(f"results/{app}-hpa-{policy}-metrics.csv")
            axs[0][col].plot(minutes, replicas, color=color, lw=1.8, ls=dashes)
            label_line_end(axs[0][col], f"política {policy.upper()}", minutes[-1], replicas[-1],
                           color, above=(policy == "a"))
            axs[1][col].plot(minutes, cpu, color=color, lw=1.8, ls=dashes)
        axs[0][col].set_title(app, fontsize=11)
        axs[1][col].set_xlabel("minutos")
    for ax in axs.flat:
        style_axis(ax)
    axs[0][0].set_ylabel("réplicas prontas")
    axs[1][0].set_ylabel("CPU total (milicores)")
    fig.tight_layout()
    fig.savefig(f"{OUTPUT_DIR}/hpa_replicas_cpu.png", dpi=150)
    plt.close(fig)


def plot_throughput_and_p95():
    fig, axs = plt.subplots(2, 3, figsize=(12, 6))
    bar_labels = ["HPA A", "HPA B", "VPA\nOFF", "VPA\nAUTO"]
    for col, app in enumerate(APPS):
        throughput, p95 = zip(*[read_k6_summary(f"results/{app}-{c}-k6.json") for c in CONFIGURATIONS])
        for row, values in enumerate((throughput, p95)):
            ax = axs[row][col]
            bars = ax.bar(bar_labels, values, color=GRAY, width=0.6)
            for bar, value in zip(bars, values):
                ax.annotate(f"{value:,.0f}".replace(",", "."),
                            (bar.get_x() + bar.get_width() / 2, bar.get_height()),
                            ha="center", va="bottom", fontsize=8.5)
            ax.margins(y=0.2)
            style_axis(ax)
        axs[0][col].set_title(app, fontsize=11)
    axs[0][0].set_ylabel("vazão (req/s)")
    axs[1][0].set_ylabel("p95 (ms)")
    fig.tight_layout()
    fig.savefig(f"{OUTPUT_DIR}/desempenho_por_config.png", dpi=150)
    plt.close(fig)


def vpa_recommendation_and_applied(app):
    rows = list(csv.DictReader(open(f"results/{app}-vpa-auto-vpa.csv")))
    recommendations = [r["vpa_target_cpu"] for r in rows if r["vpa_target_cpu"]]
    final_recommendation = to_milicores(recommendations[-1]) if recommendations else 0
    last_timestamp = rows[-1]["timestamp"]
    applied = max(to_milicores(r["cpu_request"]) for r in rows if r["timestamp"] == last_timestamp)
    return final_recommendation, applied


def plot_vpa_requests():
    original = {app: 250 for app in APPS}
    recommended, applied = {}, {}
    for app in APPS:
        recommended[app], applied[app] = vpa_recommendation_and_applied(app)
    fig, ax = plt.subplots(figsize=(8.5, 4.3))
    positions = range(len(APPS))
    width = 0.27
    series = ((original, "white", "request original"),
              (recommended, "#bbbbbb", "recomendação final do VPA"),
              (applied, "#444444", "aplicado pelo modo Auto"))
    for offset, (values, color, label) in enumerate(series):
        bar_positions = [p + (offset - 1) * width for p in positions]
        bars = ax.bar(bar_positions, [values[a] for a in APPS], width=width - 0.03,
                      color=color, edgecolor="black", lw=0.8, label=label)
        for bar in bars:
            ax.annotate(f"{bar.get_height():.0f}m",
                        (bar.get_x() + bar.get_width() / 2, bar.get_height()),
                        ha="center", va="bottom", fontsize=9)
    ax.set_xticks(list(positions))
    ax.set_xticklabels(APPS)
    ax.set_ylabel("CPU request (milicores)")
    ax.legend(frameon=False, fontsize=9)
    ax.margins(y=0.15)
    ax.grid(axis="y", alpha=0.3, lw=0.4)
    ax.spines[["top", "right"]].set_visible(False)
    fig.tight_layout()
    fig.savefig(f"{OUTPUT_DIR}/vpa_requests.png", dpi=150)
    plt.close(fig)


def plot_io_bound_memory():
    fig, ax = plt.subplots(figsize=(8.5, 3.8))
    for configuration, color, dashes in (("vpa-off", BLACK, "-"), ("vpa-auto", GRAY, "--")):
        minutes, _, _, memory = read_metrics_csv(f"results/io-bound-{configuration}-metrics.csv")
        ax.plot(minutes, memory, color=color, lw=1.8, ls=dashes)
        label_line_end(ax, configuration.replace("vpa-", "VPA "), minutes[-1], memory[-1],
                       color, above=True)
    ax.set_xlabel("minutos")
    ax.set_ylabel("memória total (Mi)")
    style_axis(ax)
    fig.tight_layout()
    fig.savefig(f"{OUTPUT_DIR}/io_bound_memoria.png", dpi=150)
    plt.close(fig)


if __name__ == "__main__":
    os.makedirs(OUTPUT_DIR, exist_ok=True)
    plot_hpa_replicas_and_cpu()
    plot_throughput_and_p95()
    plot_vpa_requests()
    plot_io_bound_memory()
    print("graficos gerados em", OUTPUT_DIR)
