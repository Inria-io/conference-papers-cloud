#!/usr/bin/env python3
"""Publish a small set of CloudWatch metrics from the private cluster."""
import json
import re
import subprocess
import urllib.request
from pathlib import Path

ROOT = Path("/opt/conference")
cfg = dict(line.strip().split("=", 1) for line in (ROOT / "config.env").read_text().splitlines())
namespace = cfg["PREFIX"]


def kubectl(*args):
    return json.loads(subprocess.check_output(["k3s", "kubectl", *args, "-o", "json"]))


def sample(text, metric):
    pattern = rf"^{re.escape(metric)}(?:\{{[^}}]*\}})?\s+([0-9.eE+-]+)$"
    return sum(float(n) for n in re.findall(pattern, text, re.MULTILINE))


pods = kubectl("-n", "conference", "get", "pods", "-l", "app=conference-papers")["items"]
ready = restarts = 0
current = {}
for pod in pods:
    status = pod["status"]
    restarts += sum(c.get("restartCount", 0) for c in status.get("containerStatuses", []))
    if any(c["type"] == "Ready" and c["status"] == "True" for c in status.get("conditions", [])):
        ready += 1
    else:
        continue
    try:
        with urllib.request.urlopen(f"http://{status['podIP']}:8000/metrics", timeout=4) as response:
            data = response.read().decode()
        current[pod["metadata"]["uid"]] = [
            sample(data, "http_requests_total"),
            sum(float(n) for n in re.findall(r'^http_requests_total\{[^}]*status="5\d\d"[^}]*\}\s+([\d.eE+-]+)$', data, re.MULTILINE)),
            sample(data, "http_request_duration_seconds_sum"),
            sample(data, "http_request_duration_seconds_count"),
        ]
    except Exception:
        continue
previous_file = ROOT / "previous-metrics.json"
previous = json.loads(previous_file.read_text()) if previous_file.exists() else {}
delta = [0.0] * 4
for uid, values in current.items():
    if uid in previous:
        for i, value in enumerate(values):
            delta[i] += max(0.0, value - previous[uid][i])
previous_file.write_text(json.dumps(current))
hpa = kubectl("-n", "conference", "get", "hpa", "conference-papers")
metrics = {
    "ReadyPods": ready,
    "PodRestarts": restarts,
    "HPADesiredReplicas": hpa["status"].get("desiredReplicas", 2),
    "RequestsPerMinute": delta[0],
    "ErrorsPerMinute": delta[1],
    "MeanLatencyMs": 1000 * delta[2] / delta[3] if delta[3] else 0,
}
# kubectl top returns usage percentages relative to node allocatable capacity.
try:
    rows = subprocess.check_output(["k3s", "kubectl", "top", "nodes", "--no-headers"], text=True).splitlines()
    metrics["NodeCPUPercent"] = max(int(row.split()[2].rstrip("%")) for row in rows)
    metrics["NodeMemoryPercent"] = max(int(row.split()[4].rstrip("%")) for row in rows)
except (subprocess.CalledProcessError, ValueError, IndexError):
    pass
payload = [{"MetricName": key, "Value": value} for key, value in metrics.items()]
subprocess.run(["aws", "--region", cfg["AWS_DEFAULT_REGION"], "cloudwatch", "put-metric-data", "--namespace", namespace, "--metric-data", json.dumps(payload)], check=True)
