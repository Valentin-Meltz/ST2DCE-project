import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "grafana" / "dashboards" / "task-api.json"

FILTER = 'namespace="task-api",service="task-api"'
HTTP = f"http_requests_total{{{FILTER}}}"
ERRORS = f'http_requests_total{{{FILTER},status_code=~"5.."}}'
UP = f"up{{{FILTER}}}"

RATE = f"sum(rate({HTTP}[5m]))"

ERROR_RATE = (
    f"100 * (sum(rate({ERRORS}[5m])) "
    f"or (0 * {RATE})) / {RATE}"
)

SUCCESS_RATE = f"100 - ({ERROR_RATE})"

SLO_TOTAL = f"sum(increase({HTTP}[24h]))"

SLO_ERRORS = (
    f"(sum(increase({ERRORS}[24h])) "
    f"or (0 * {SLO_TOTAL}))"
)

SLO_SUCCESS = (
    f"100 * (1 - {SLO_ERRORS} / {SLO_TOTAL})"
)

ERROR_BUDGET = (
    f"100 * ({SLO_ERRORS} / {SLO_TOTAL}) / 0.001"
)


def latency(quantile):
    return (
        f"histogram_quantile({quantile}, "
        f"sum by (le) "
        f"(rate(http_request_duration_seconds_bucket"
        f"{{{FILTER}}}[5m])))"
    )


panels = []


def panel(
        title,
        query,
        panel_type,
        x,
        y,
        width,
        height,
        unit="short",
        thresholds=None,
        minimum=None,
        maximum=None,
        legend="",
        description="",
):
    defaults = {
        "unit": unit,
        "decimals": 2,
        "color": {"mode": "thresholds"},
        "thresholds": {
            "mode": "absolute",
            "steps": thresholds or [
                {"color": "green", "value": None}
            ],
        },
    }

    if minimum is not None:
        defaults["min"] = minimum

    if maximum is not None:
        defaults["max"] = maximum

    options = {}

    if panel_type in ("stat", "gauge"):
        options = {
            "reduceOptions": {
                "calcs": ["lastNotNull"],
                "fields": "",
                "values": False,
            },
            "colorMode": "value",
        }

    if panel_type == "timeseries":
        defaults["color"] = {"mode": "palette-classic"}
        options = {
            "legend": {
                "displayMode": "table",
                "placement": "bottom",
                "calcs": ["lastNotNull", "max"],
            },
            "tooltip": {"mode": "multi"},
        }

    panels.append({
        "id": len(panels) + 1,
        "title": title,
        "description": description,
        "type": panel_type,
        "datasource": {
            "type": "prometheus",
            "uid": "prometheus",
        },
        "gridPos": {
            "x": x,
            "y": y,
            "w": width,
            "h": height,
        },
        "targets": [{
            "refId": "A",
            "expr": query,
            "legendFormat": legend,
            "instant": panel_type in ("stat", "gauge"),
            "range": panel_type == "timeseries",
        }],
        "fieldConfig": {
            "defaults": defaults,
            "overrides": [],
        },
        "options": options,
    })


def row(title, y):
    panels.append({
        "id": len(panels) + 1,
        "title": title,
        "type": "row",
        "collapsed": False,
        "gridPos": {
            "x": 0,
            "y": y,
            "w": 24,
            "h": 1,
        },
        "panels": [],
    })


# ==========================================
# OVERVIEW
# ==========================================

row("01 - Service Overview", 0)

panel(
    "Available replicas",
    f"sum({UP}) or vector(0)",
    "stat",
    0, 1, 6, 5,
    thresholds=[
        {"color": "red", "value": None},
        {"color": "orange", "value": 1},
        {"color": "green", "value": 2},
    ],
    description="Number of successfully scraped replicas.",
)

panel(
    "HTTP success rate",
    SUCCESS_RATE,
    "gauge",
    6, 1, 6, 5,
    unit="percent",
    minimum=0,
    maximum=100,
    thresholds=[
        {"color": "red", "value": None},
        {"color": "orange", "value": 95},
        {"color": "green", "value": 99.9},
    ],
)

panel(
    "HTTP 5xx error rate",
    ERROR_RATE,
    "gauge",
    12, 1, 6, 5,
    unit="percent",
    minimum=0,
    maximum=100,
    thresholds=[
        {"color": "green", "value": None},
        {"color": "orange", "value": 1},
        {"color": "red", "value": 5},
    ],
)

panel(
    "P95 latency",
    latency(0.95),
    "stat",
    18, 1, 6, 5,
    unit="s",
    thresholds=[
        {"color": "green", "value": None},
        {"color": "orange", "value": 0.2},
        {"color": "red", "value": 0.5},
    ],
)


# ==========================================
# RED METHOD
# ==========================================

row("02 - RED Metrics", 6)

panel(
    "Request rate",
    RATE,
    "timeseries",
    0, 7, 12, 8,
    unit="reqps",
    legend="Requests/s",
)

panel(
    "HTTP responses by status code",
    f"sum by (status_code) (rate({HTTP}[5m]))",
    "timeseries",
    12, 7, 12, 8,
    unit="reqps",
    legend="{{status_code}}",
)

panel(
    "HTTP 5xx error rate",
    ERROR_RATE,
    "timeseries",
    0, 15, 8, 8,
    unit="percent",
)

panel(
    "P95 latency",
    latency(0.95),
    "timeseries",
    8, 15, 8, 8,
    unit="s",
)

panel(
    "P99 latency",
    latency(0.99),
    "timeseries",
    16, 15, 8, 8,
    unit="s",
)


# ==========================================
# INFRASTRUCTURE
# ==========================================

row("03 - Infrastructure", 23)

panel(
    "Traffic by replica",
    f"sum by (pod) (rate({HTTP}[5m]))",
    "timeseries",
    0, 24, 12, 8,
    unit="reqps",
    legend="{{pod}}",
)

panel(
    "PostgreSQL connection pool",
    f"sum by (state) (db_pool_connections{{{FILTER}}})",
    "timeseries",
    12, 24, 12, 8,
    legend="{{state}}",
)

panel(
    "Node.js process memory",
    f"process_resident_memory_bytes{{{FILTER}}}",
    "timeseries",
    0, 32, 12, 8,
    unit="bytes",
    legend="{{pod}}",
)

panel(
    "Node.js CPU usage",
    f"100 * rate(process_cpu_seconds_total{{{FILTER}}}[5m])",
    "timeseries",
    12, 32, 12, 8,
    unit="percent",
    legend="{{pod}}",
    description="CPU usage relative to one CPU core.",
)


# ==========================================
# SLO
# ==========================================

row("04 - Service Level Objectives", 40)

panel(
    "HTTP success rate - 24h",
    SLO_SUCCESS,
    "gauge",
    0, 41, 12, 7,
    unit="percent",
    minimum=0,
    maximum=100,
    thresholds=[
        {"color": "red", "value": None},
        {"color": "green", "value": 99.9},
    ],
    description="Objective: 99.9% of requests without HTTP 5xx.",
)

panel(
    "Error budget consumed - 24h",
    ERROR_BUDGET,
    "stat",
    12, 41, 12, 7,
    unit="percent",
    minimum=0,
    thresholds=[
        {"color": "green", "value": None},
        {"color": "orange", "value": 50},
        {"color": "red", "value": 100},
    ],
    description="Percentage of the 0.1% error budget consumed.",
)


dashboard = {
    "id": None,
    "uid": "task-api-observability",
    "title": "Task API - Observability & SLO",
    "description": "RED metrics, infrastructure monitoring and SLO.",
    "tags": ["devops", "task-api", "observability", "slo"],
    "timezone": "browser",
    "schemaVersion": 39,
    "version": 1,
    "editable": True,
    "refresh": "15s",
    "time": {
        "from": "now-15m",
        "to": "now",
    },
    "templating": {"list": []},
    "panels": panels,
}

OUTPUT.parent.mkdir(parents=True, exist_ok=True)

OUTPUT.write_text(
    json.dumps(dashboard, indent=2) + "\n",
    encoding="utf-8",
    )

print(f"Dashboard generated: {OUTPUT}")
print(f"Total panels: {len(panels)}")