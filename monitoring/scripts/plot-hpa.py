#!/usr/bin/env python3

"""Generate an HPA evaluation chart from recorded Kubernetes metrics."""

import argparse
import csv
from datetime import datetime, timezone
from pathlib import Path

import matplotlib

matplotlib.use("Agg")

import matplotlib.dates as mdates
import matplotlib.pyplot as plt
from matplotlib.ticker import MaxNLocator


def parse_timestamp(value):
    return datetime.strptime(
        value.strip(), "%Y-%m-%dT%H:%M:%SZ"
    ).replace(tzinfo=timezone.utc)


def load_metrics(csv_path):
    with csv_path.open(encoding="utf-8") as file:
        rows = list(csv.DictReader(file))

    if not rows:
        raise ValueError("The metrics CSV is empty.")

    timestamps = [parse_timestamp(row["timestamp"]) for row in rows]

    cpu = [
        float(row["cpu_percent"])
        if row["cpu_percent"] not in ("NA", "")
        else float("nan")
        for row in rows
    ]

    targets = [int(row["target_percent"]) for row in rows]
    desired = [int(row["desired_replicas"]) for row in rows]
    available = [int(row["available_replicas"]) for row in rows]

    return timestamps, cpu, targets, desired, available


def load_test_window(log_path):
    start = None
    end = None

    for line in log_path.read_text(encoding="utf-8").splitlines():
        if line.startswith("Start time:"):
            start = parse_timestamp(line.split(": ", 1)[1])

        if line.startswith("End time:"):
            end = parse_timestamp(line.split(": ", 1)[1])

    if start is None or end is None or end <= start:
        raise ValueError("Invalid load test timestamps.")

    return start, end


def generate_chart(csv_path, log_path, output_path):
    timestamps, cpu, targets, desired, available = load_metrics(csv_path)
    load_start, load_end = load_test_window(log_path)

    if not timestamps[0] <= load_start < load_end <= timestamps[-1]:
        raise ValueError("The observation does not cover the load test.")

    valid_cpu = [
        (timestamp, value)
        for timestamp, value in zip(timestamps, cpu)
        if value == value
    ]

    if not valid_cpu:
        raise ValueError("No CPU metrics available.")

    peak_time, peak_cpu = max(valid_cpu, key=lambda point: point[1])
    duration = int((load_end - load_start).total_seconds())

    navy = "#14213D"
    blue = "#2563EB"
    green = "#059669"
    red = "#DC2626"
    gray = "#64748B"
    grid = "#E2E8F0"
    highlight = "#DBEAFE"

    fig, (cpu_axis, replica_axis) = plt.subplots(
        2,
        1,
        figsize=(14, 8),
        sharex=True,
        gridspec_kw={"height_ratios": [1.35, 1]},
    )

    fig.patch.set_facecolor("white")

    fig.suptitle(
        "Task API — Horizontal Pod Autoscaling",
        fontsize=22,
        fontweight="bold",
        color=navy,
        x=0.08,
        y=0.96,
        ha="left",
    )

    fig.text(
        0.08,
        0.905,
        (
            f"Kubernetes load test  |  {duration}s of traffic"
            f"  |  {timestamps[0]:%d %B %Y}  |  UTC"
        ),
        fontsize=11,
        color=gray,
    )

    for axis in (cpu_axis, replica_axis):
        axis.set_facecolor("white")

        axis.axvspan(
            load_start,
            load_end,
            color=highlight,
            alpha=0.65,
            zorder=0,
        )

        axis.axvline(
            load_start,
            color=blue,
            linestyle=":",
            linewidth=1.2,
        )

        axis.axvline(
            load_end,
            color=blue,
            linestyle=":",
            linewidth=1.2,
        )

        axis.grid(
            axis="y",
            color=grid,
            linewidth=0.9,
        )

        axis.set_axisbelow(True)

        for spine in ("top", "right", "left"):
            axis.spines[spine].set_visible(False)

        axis.spines["bottom"].set_color(grid)
        axis.tick_params(colors=gray, labelsize=10, length=0, pad=8)

    cpu_axis.plot(
        timestamps,
        cpu,
        color=blue,
        linewidth=2.8,
        marker="o",
        markersize=3.5,
        label="CPU utilization",
    )

    cpu_axis.plot(
        timestamps,
        targets,
        color=red,
        linewidth=1.8,
        linestyle="--",
        label="HPA target",
    )

    cpu_axis.fill_between(
        timestamps,
        cpu,
        color=blue,
        alpha=0.06,
    )

    cpu_axis.scatter(
        peak_time,
        peak_cpu,
        color=blue,
        s=65,
        zorder=5,
    )

    cpu_axis.annotate(
        f"Peak: {peak_cpu:.0f}%",
        xy=(peak_time, peak_cpu),
        xytext=(12, 12),
        textcoords="offset points",
        fontsize=11,
        fontweight="bold",
        color=blue,
    )

    cpu_axis.set_ylabel(
        "CPU utilization\n(% of request)",
        fontsize=11,
        color=navy,
        labelpad=15,
    )

    cpu_axis.set_ylim(
        0,
        max(peak_cpu, max(targets)) * 1.35,
    )

    cpu_axis.text(
        load_start + (load_end - load_start) / 2,
        0.95,
        "LOAD TEST",
        transform=cpu_axis.get_xaxis_transform(),
        ha="center",
        va="top",
        color=blue,
        fontsize=10,
        fontweight="bold",
    )

    cpu_axis.legend(
        loc="upper right",
        frameon=False,
        fontsize=10,
    )

    replica_axis.step(
        timestamps,
        desired,
        where="post",
        color=gray,
        linewidth=2,
        linestyle="--",
        label="Desired replicas",
    )

    replica_axis.step(
        timestamps,
        available,
        where="post",
        color=green,
        linewidth=3,
        label="Available replicas",
    )

    replica_axis.fill_between(
        timestamps,
        available,
        step="post",
        color=green,
        alpha=0.08,
    )

    replica_axis.set_ylabel(
        "API replicas",
        fontsize=11,
        color=navy,
        labelpad=15,
    )

    replica_axis.set_ylim(0, max(max(desired), max(available)) + 1)
    replica_axis.yaxis.set_major_locator(MaxNLocator(integer=True))

    replica_axis.xaxis.set_major_locator(
        mdates.AutoDateLocator(minticks=6, maxticks=12)
    )

    replica_axis.xaxis.set_major_formatter(
        mdates.DateFormatter("%H:%M:%S", tz=timezone.utc)
    )

    replica_axis.set_xlim(timestamps[0], timestamps[-1])

    replica_axis.set_xlabel(
        "Observation time (UTC)",
        fontsize=11,
        color=navy,
        labelpad=12,
    )

    replica_axis.legend(
        loc="upper right",
        frameon=False,
        fontsize=10,
    )

    fig.text(
        0.08,
        0.025,
        "ST2DCE  |  Task API  |  Source: Kubernetes HPA and Deployment metrics",
        fontsize=9,
        color=gray,
    )

    fig.subplots_adjust(
        left=0.10,
        right=0.96,
        top=0.85,
        bottom=0.14,
        hspace=0.20,
    )

    fig.savefig(
        output_path,
        dpi=180,
        facecolor="white",
        bbox_inches="tight",
    )

    plt.close(fig)

    print(f"Chart generated: {output_path}")
    print(f"Samples: {len(timestamps)}")
    print(f"Peak CPU utilization: {peak_cpu:.0f}%")
    print(f"Maximum available replicas: {max(available)}")
    print(f"Final available replicas: {available[-1]}")
    print(f"Load test duration: {duration}s")


def main():
    parser = argparse.ArgumentParser(
        description="Generate an HPA evaluation chart."
    )

    parser.add_argument("csv", type=Path)
    parser.add_argument("log", type=Path)
    parser.add_argument("output", type=Path)

    args = parser.parse_args()

    generate_chart(args.csv, args.log, args.output)


if __name__ == "__main__":
    main()