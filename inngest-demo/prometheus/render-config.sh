#!/bin/sh
# Prometheus does not expand environment variables in its config file,
# so this step writes prometheus.yml from the .env values.
set -eu
: "${INNGEST_PROM_KEY:?Set INNGEST_PROM_KEY in .env}"
: "${OODLE_COLLECTOR_DOMAIN:?Set OODLE_COLLECTOR_DOMAIN in .env}"
: "${OODLE_INSTANCE_ID:?Set OODLE_INSTANCE_ID in .env}"
: "${OODLE_API_KEY:?Set OODLE_API_KEY in .env}"
out=/etc/prometheus/prometheus.yml
cat > "$out" <<YAML
global:
  external_labels:
    source: inngest-demo

remote_write:
  - url: https://${OODLE_COLLECTOR_DOMAIN}/v1/prometheus/${OODLE_INSTANCE_ID}/write
    name: oodle-remote-write
    headers:
      X-API-KEY: "${OODLE_API_KEY}"

scrape_configs:
  - job_name: inngest-${INNGEST_ENV:-production}
    # The export refreshes every 5 to 15 minutes on most plans.
    # A faster scrape adds load and no new data.
    scrape_interval: 360s
    # The export carries its own labels and timestamps.
    honor_labels: true
    honor_timestamps: true
    static_configs:
      - targets: ["api.inngest.com:443"]
    metrics_path: "/v1/prom/${INNGEST_ENV:-production}"
    scheme: https
    authorization:
      type: Bearer
      credentials: "${INNGEST_PROM_KEY}"
YAML
echo "Wrote $out"
