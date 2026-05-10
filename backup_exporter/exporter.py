import os
import sys
from http.server import BaseHTTPRequestHandler, HTTPServer
from datetime import datetime, timezone

import boto3
from botocore.client import Config
from botocore.exceptions import ClientError
from prometheus_client import CollectorRegistry, Gauge, generate_latest, CONTENT_TYPE_LATEST

ENDPOINT = os.environ["MINIO_ENDPOINT"]
USER = os.environ["MINIO_USER"]
PASSWORD = os.environ["MINIO_PASSWORD"]
BUCKET = os.environ["BUCKET_BACKUP_NAME"]
PORT = int(os.environ.get("BACKUP_EXPORTER_PORT", "9188"))

registry = CollectorRegistry()
g_last_ts = Gauge("billing_backup_last_timestamp_seconds",
                  "Unix timestamp of the most recent backup", registry=registry)
g_last_size = Gauge("billing_backup_last_size_bytes",
                    "Size in bytes of the most recent backup", registry=registry)
g_total_size = Gauge("billing_backup_total_size_bytes",
                     "Total size in bytes across all backups in the bucket", registry=registry)
g_count = Gauge("billing_backup_count",
                "Number of backup objects currently in the bucket", registry=registry)
g_age = Gauge("billing_backup_age_seconds",
              "Seconds since the most recent backup", registry=registry)

s3 = boto3.client(
    "s3",
    endpoint_url=f"http://{ENDPOINT}",
    aws_access_key_id=USER,
    aws_secret_access_key=PASSWORD,
    config=Config(signature_version="s3v4"),
    region_name="us-east-1",
)


def refresh():
    try:
        objects = []
        token = None
        while True:
            kwargs = {"Bucket": BUCKET}
            if token:
                kwargs["ContinuationToken"] = token
            resp = s3.list_objects_v2(**kwargs)
            objects.extend(resp.get("Contents", []) or [])
            if not resp.get("IsTruncated"):
                break
            token = resp.get("NextContinuationToken")

        if not objects:
            g_last_ts.set(0)
            g_last_size.set(0)
            g_total_size.set(0)
            g_count.set(0)
            g_age.set(0)
            return

        latest = max(objects, key=lambda o: o["LastModified"])
        latest_ts = latest["LastModified"].astimezone(timezone.utc).timestamp()
        now = datetime.now(timezone.utc).timestamp()
        g_last_ts.set(latest_ts)
        g_last_size.set(latest["Size"])
        g_total_size.set(sum(o["Size"] for o in objects))
        g_count.set(len(objects))
        g_age.set(max(0, now - latest_ts))
    except ClientError as e:
        print(f"[backup_exporter] S3 error: {e}", file=sys.stderr, flush=True)
    except Exception as e:
        print(f"[backup_exporter] error: {e}", file=sys.stderr, flush=True)


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/metrics":
            refresh()
            data = generate_latest(registry)
            self.send_response(200)
            self.send_header("Content-Type", CONTENT_TYPE_LATEST)
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)
        elif self.path == "/healthz":
            self.send_response(200)
            self.send_header("Content-Type", "text/plain")
            self.end_headers()
            self.wfile.write(b"ok")
        else:
            self.send_response(404)
            self.end_headers()

    def log_message(self, fmt, *args):
        pass


if __name__ == "__main__":
    print(f"[backup_exporter] listening on :{PORT}, bucket={BUCKET}, endpoint={ENDPOINT}", flush=True)
    HTTPServer(("0.0.0.0", PORT), Handler).serve_forever()
