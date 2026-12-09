# Inngest Cloud → Oodle

Send Inngest Cloud metrics to Oodle with a Prometheus server, and APM traces
with the Datadog Agent. The Agent can stay in your own hosting after you
leave Datadog.

## Architecture

```
Inngest Cloud ──(HTTP: run functions)──► app (Inngest SDK + dd-trace)
      │                                        │ APM spans
      │ scrape: api.inngest.com                ▼
      ▼                                  Datadog Agent ──► Oodle
 Prometheus ──remote_write──► Oodle
```

- **Metrics:** a Prometheus server scrapes the Inngest Prometheus export and
  writes the samples to Oodle with `remote_write`.
- **Traces:** the app creates spans with `dd-trace`. The Datadog Agent sends
  them to Oodle.
- Inngest's own Datadog export goes from Inngest Cloud to Datadog. It cannot
  reach Oodle, so this demo does not use it.

The scrape job is the config that the Inngest dashboard generates:

```yaml
scrape_configs:
  - job_name: 'inngest-production'
    scrape_interval: '360s'
    honor_labels: true
    honor_timestamps: true
    static_configs:
      - targets: ['api.inngest.com:443']
    metrics_path: '/v1/prom/production'
    scheme: 'https'
    authorization:
      type: 'Bearer'
      credentials: '<INNGEST_PROM_KEY>'
```

`prometheus/prometheus.yml.tmpl` is the full config, with the Oodle
`remote_write` block. `prometheus/render-config.sh` fills it from `.env`.

## Metrics in the Prometheus export

The live export has 11 metric names, all with an `fn` label (`<app-id>-<function-id>`):

- `inngest_function_run_{scheduled,started,ended}_total`
- `inngest_function_run_rate_limited_total`
- `inngest_sdk_req_{scheduled,started,ended}_total`
- `inngest_step_output_bytes_total`
- `inngest_steps_{scheduled,running,sleeping}`

The `ended` counters also have a lowercase `status` label, for example
`completed` and `failed`. Counters have a `date` label.

The Inngest docs list 9 of these. `rate_limited` and `steps_sleeping` are not
in the docs, but the live export has them. The Datadog export also has
`metric_export_integration_healthy`. The Prometheus export has no
equivalent, so alert on the scrape itself: `up{job="inngest-production"}`.

Prometheus keeps the original names, so they appear in Oodle without changes.

## Setup

1. Use an Inngest Cloud account on a paid plan. The Prometheus export needs a
   paid plan.
2. Inngest Cloud calls the app over HTTP, so the app needs a public URL. The
   `tunnel` service gives a temporary one with Cloudflare quick tunnels. It
   needs no account. After `make up`, run `make tunnel-url`. In the Inngest
   dashboard, sync the app at `https://<tunnel-url>/api/inngest`. The URL
   changes each time the tunnel service starts, so sync again after a restart.
   To use your own URL instead, remove the `tunnel` service.
3. Copy the env file and fill it in:
   ```bash
   cp .env.example .env
   ```
   - Oodle values: Settings → Integrations → Prometheus.
   - Event key and signing key: Inngest dashboard.
   - `INNGEST_PROM_KEY` and `INNGEST_ENV`: Integrations → Prometheus in the
     Inngest dashboard. The key is the `credentials` value of the generated
     scrape config. The environment is the last part of its `metrics_path`.
   - Optional: `APP_PORT`, `PROMETHEUS_PORT`, `EVENT_INTERVAL_SECONDS`.
4. Start the demo (then do step 2):
   ```bash
   make up
   ```
5. Check the scrape target:
   ```bash
   make targets
   ```

## What the app does

| Function | Behavior | What it shows |
|----------|----------|---------------|
| `process-order` | Three steps, always succeeds | Normal runs, step output bytes |
| `sync-inventory` | Fails about one run in four | `status` = `Failed` on `function_run_ended` |
| `send-digest` | Rate limit of one run a minute for each customer | Skipped runs that do not fail |
| `follow-up` | Sleeps 30 seconds in a step | Long-lived runs |

A load generator sends one event every `EVENT_INTERVAL_SECONDS` seconds.

The app runs the Inngest SDK in Cloud mode (`INNGEST_DEV=0`). Without it the
SDK runs in dev mode and sends events to a local dev server.

## Expect a delay

Inngest refreshes the export every 5 to 15 minutes on most plans. The first
scrape runs at start, and the next runs after the scrape interval. Metrics
appear in Oodle after that delay. When you query, use a window of an hour
or more. Traces appear within a minute or two.

## Verify

```bash
oodle metrics names --start -1h --end now | grep -i inngest
oodle traces list --service inngest-demo-app --start -30m --end now --limit 5
```

## Known limits

- The Prometheus log can show `samples that are too old or are too far into
  the future`. The scrape config from Inngest has `honor_timestamps: true`.
  Some samples are dropped, and the series still reach Oodle.
- The Datadog Agent sends some of its own data to Datadog intake hosts for
  database monitoring and network devices. Datadog rejects it with `403`
  because the key is an Oodle key. Turn off those Agent features before you
  use this setup beyond a demo.

## Collect the export with the Datadog Agent

The Agent can scrape the same export. This suits a team that already runs the
Agent and does not want a Prometheus server. `datadog/openmetrics.yaml` is an
OpenMetrics check with the `dd_openmetrics` namespace. The Agent reads the key and the
environment from `INNGEST_PROM_KEY` and `INNGEST_ENV`. The check sends the data
to Oodle through the same Datadog URL as the other Agent data.

The Agent changes metric names and drops the timestamps of the export, so
these series do not match the `inngest_*` names of the Prometheus path.

## Alert on terminal failures

Use `function_run_ended` with `status:Failed`, grouped by `fn`. Inngest
reports a failed run in more than one export, so count over an hour and set
the threshold above the repeat count.

## Cleanup

```bash
make clean
```
