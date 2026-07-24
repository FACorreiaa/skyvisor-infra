locals {
  # Each rule: Loki instant query (A) -> reduce last (B) -> threshold (C).
  # Log-line anchors mirror slog messages in skyvisor-api/skyvisor-insight-client.
  skyvisor_rules = {
    watch-worker-failing = {
      title     = "Watch worker failing"
      expr      = "sum by (namespace) (count_over_time({namespace=~\"staging|production\", app=\"api\"} |~ \"list active watches|update watch snapshot\" [10m]))"
      window_s  = 600
      threshold = 3 # tolerate transient provider errors; fire on >3 in 10m
      severity  = "critical"
      summary   = "The flight watch worker is failing repeatedly in {{ $labels.namespace }} (watches stop updating and alerts stop sending)."
    }
    alert-delivery-failing = {
      title     = "Alert delivery failing"
      expr      = "sum by (namespace) (count_over_time({namespace=~\"staging|production\", app=\"api\"} |~ \"send flight alert email|send push alert\" [15m]))"
      window_s  = 900
      threshold = 3
      severity  = "warning"
      summary   = "Watch alert email/push delivery is failing in {{ $labels.namespace }}."
    }
    stripe-webhook-failing = {
      title     = "Stripe billing failure"
      expr      = "sum by (namespace) (count_over_time({namespace=~\"staging|production\", app=\"api\"} |~ \"stripe checkout|stripe portal|apply subscription plan|activate pro from checkout\" [10m]))"
      window_s  = 600
      threshold = 0 # any billing failure is money on the floor
      severity  = "critical"
      summary   = "Stripe checkout/webhook processing failed in {{ $labels.namespace }}."
    }
    assistant-provider-failing = {
      title     = "AI assistant provider failing"
      expr      = "sum by (namespace) (count_over_time({namespace=~\"staging|production\", app=\"api\"} |= \"assistant\" |= \"error\" [15m]))"
      window_s  = 900
      threshold = 5
      severity  = "warning"
      summary   = "The AI assistant provider is erroring repeatedly in {{ $labels.namespace }}."
    }
    migration-job-failed = {
      title     = "Database migration failed"
      expr      = "sum by (namespace) (count_over_time({namespace=~\"staging|production\", container=\"migrate\"} |~ \"error|failed\" [30m]))"
      window_s  = 1800
      threshold = 0
      severity  = "critical"
      summary   = "A PreSync database migration job logged a failure in {{ $labels.namespace }} — the deploy is blocked."
    }
    web-panic-or-crash = {
      title     = "Web client panics"
      expr      = "sum by (namespace) (count_over_time({namespace=~\"staging|production\", app=\"web\"} |~ \"panic|runtime error\" [10m]))"
      window_s  = 600
      threshold = 0
      severity  = "critical"
      summary   = "The web frontend logged a panic in {{ $labels.namespace }}."
    }
  }
}

resource "grafana_folder" "skyvisor_alerts" {
  title = "SkyVisor"
}

resource "grafana_rule_group" "skyvisor_log_alerts" {
  name             = "skyvisor-log-alerts"
  folder_uid       = grafana_folder.skyvisor_alerts.uid
  interval_seconds = 60

  dynamic "rule" {
    for_each = local.skyvisor_rules
    content {
      name           = rule.value.title
      condition      = "C"
      no_data_state  = "OK"
      exec_err_state = "Error"
      for            = "0s"

      annotations = {
        summary = rule.value.summary
      }

      labels = {
        severity = rule.value.severity
        team     = "skyvisor"
      }

      data {
        ref_id         = "A"
        datasource_uid = var.loki_datasource_uid
        relative_time_range {
          from = rule.value.window_s
          to   = 0
        }
        model = jsonencode({
          refId     = "A"
          expr      = rule.value.expr
          queryType = "instant"
        })
      }

      data {
        ref_id         = "B"
        datasource_uid = "__expr__"
        relative_time_range {
          from = 0
          to   = 0
        }
        model = jsonencode({
          refId      = "B"
          type       = "reduce"
          expression = "A"
          reducer    = "last"
        })
      }

      data {
        ref_id         = "C"
        datasource_uid = "__expr__"
        relative_time_range {
          from = 0
          to   = 0
        }
        model = jsonencode({
          refId      = "C"
          type       = "threshold"
          expression = "B"
          conditions = [{
            evaluator = {
              type   = "gt"
              params = [rule.value.threshold]
            }
          }]
        })
      }
    }
  }
}
