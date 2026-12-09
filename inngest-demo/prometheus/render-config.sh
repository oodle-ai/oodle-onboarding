#!/bin/sh
# Prometheus does not expand environment variables in its config file,
# so this step fills prometheus.yml.tmpl from the .env values.
set -eu
: "${INNGEST_PROM_KEY:?Set INNGEST_PROM_KEY in .env}"
: "${OODLE_COLLECTOR_DOMAIN:?Set OODLE_COLLECTOR_DOMAIN in .env}"
: "${OODLE_INSTANCE_ID:?Set OODLE_INSTANCE_ID in .env}"
: "${OODLE_API_KEY:?Set OODLE_API_KEY in .env}"
export INNGEST_ENV="${INNGEST_ENV:-production}"
out=/etc/prometheus/prometheus.yml
# Alpine has no envsubst. The variable list keeps any other "$" unchanged.
apk add --no-cache --quiet gettext
envsubst '${OODLE_COLLECTOR_DOMAIN} ${OODLE_INSTANCE_ID} ${OODLE_API_KEY} ${INNGEST_PROM_KEY} ${INNGEST_ENV}' \
  < /prometheus.yml.tmpl > "$out"
echo "Wrote $out"
