"""Steady traffic load test, records request status and measured latency to CSV."""
import argparse
import csv
import ssl
import time
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor

parser = argparse.ArgumentParser()
parser.add_argument("url")
parser.add_argument("--seconds", type=int, default=180)
parser.add_argument("--rps", type=int, default=20)
parser.add_argument("--output", default="load-results.csv")
args = parser.parse_args()
# The isolated class lab uses a self-signed ALB certificate.
context = ssl._create_unverified_context()


def request():
    start = time.perf_counter()
    try:
        with urllib.request.urlopen(args.url.rstrip("/") + "/api/items", timeout=10, context=context) as resp:
            resp.read()
            status = resp.status
    except urllib.error.HTTPError as exc:
        status = exc.code
    except Exception:
        status = 0
    return time.time(), status, round((time.perf_counter() - start) * 1000, 2)


with open(args.output, "w", newline="") as output, ThreadPoolExecutor(max_workers=64) as pool:
    writer = csv.writer(output)
    writer.writerow(["timestamp", "status", "latency_ms"])
    begin = time.monotonic()
    futures = []
    for index in range(args.seconds * args.rps):
        target = begin + index / args.rps
        time.sleep(max(0, target - time.monotonic()))
        futures.append(pool.submit(request))
        if len(futures) >= args.rps * 10:
            writer.writerows(f.result() for f in futures)
            output.flush()
            futures.clear()
    writer.writerows(f.result() for f in futures)
