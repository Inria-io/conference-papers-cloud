variable "config" { type = any }
variable "asg" { type = string }
variable "alb_arn_suffix" { type = string }
variable "target_arn_suffix" { type = string }
locals {
  c = var.config
  alerts = local.c.enabled ? {
    cpu       = { namespace = "AWS/EC2", metric = "CPUUtilization", threshold = local.c.cpu_alert, statistic = "Average", dimensions = { AutoScalingGroupName = var.asg } }
    errors    = { namespace = "AWS/ApplicationELB", metric = "HTTPCode_Target_5XX_Count", threshold = local.c.error_alert, statistic = "Sum", dimensions = { LoadBalancer = var.alb_arn_suffix } }
    unhealthy = { namespace = "AWS/ApplicationELB", metric = "UnHealthyHostCount", threshold = 0, statistic = "Maximum", dimensions = { LoadBalancer = var.alb_arn_suffix, TargetGroup = var.target_arn_suffix } }
    lag       = { namespace = local.c.prefix, metric = "ReplicationLag", threshold = 300, statistic = "Maximum", dimensions = { Role = "replica" } }
    disk      = { namespace = local.c.prefix, metric = "DiskUsed", threshold = 80, statistic = "Maximum", dimensions = { Role = "primary" } }
  } : {}
}
resource "aws_cloudwatch_log_group" "logs" {
  for_each          = toset(["app", "mysql"])
  name              = "/${local.c.prefix}/${each.key}"
  retention_in_days = local.c.retention
}
resource "aws_sns_topic" "alerts" {
  count = local.c.enabled ? 1 : 0
  name  = "${local.c.prefix}-alerts"
}
resource "aws_cloudwatch_metric_alarm" "alerts" {
  for_each            = local.alerts
  alarm_name          = "${local.c.prefix}-${each.key}"
  alarm_description   = "Conference Papers: ${each.key}, see dashboard and incident runbook"
  namespace           = each.value.namespace
  metric_name         = each.value.metric
  statistic           = each.value.statistic
  period              = each.key == "cpu" ? 300 : 60
  evaluation_periods  = 1
  comparison_operator = "GreaterThanThreshold"
  threshold           = each.value.threshold
  dimensions          = each.value.dimensions
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts[0].arn]
  ok_actions          = [aws_sns_topic.alerts[0].arn]
}
resource "aws_cloudwatch_query_definition" "request" {
  name            = "${local.c.prefix}/request-id"
  log_group_names = [aws_cloudwatch_log_group.logs["app"].name]
  query_string    = "fields @timestamp, @message | filter @message like /REPLACE_REQUEST_ID/ | sort @timestamp asc | limit 50"
}
resource "aws_cloudwatch_dashboard" "app" {
  count          = local.c.enabled ? 1 : 0
  dashboard_name = "${local.c.prefix}-overview"
  dashboard_body = jsonencode({
    widgets = [
      { type = "metric", x = 0, y = 0, width = 12, height = 6, properties = { region = local.c.region, title = "ALB requests and errors", metrics = [["AWS/ApplicationELB", "RequestCount", "LoadBalancer", var.alb_arn_suffix], ["AWS/ApplicationELB", "HTTPCode_Target_5XX_Count", "LoadBalancer", var.alb_arn_suffix]], stat = "Sum", period = 60 } },
      { type = "metric", x = 12, y = 0, width = 12, height = 6, properties = { region = local.c.region, title = "ALB response time", metrics = [["AWS/ApplicationELB", "TargetResponseTime", "LoadBalancer", var.alb_arn_suffix]], stat = "p95", period = 60 } },
      { type = "metric", x = 0, y = 6, width = 12, height = 6, properties = { region = local.c.region, title = "Application rate / errors / duration", metrics = [[local.c.prefix, "RequestsPerMinute"], [local.c.prefix, "ErrorsPerMinute"], [local.c.prefix, "MeanLatencyMs"]], period = 60 } },
      { type = "metric", x = 12, y = 6, width = 12, height = 6, properties = { region = local.c.region, title = "Kubernetes CPU, memory, pods and restarts", metrics = [[local.c.prefix, "NodeCPUPercent"], [local.c.prefix, "NodeMemoryPercent"], [local.c.prefix, "ReadyPods"], [local.c.prefix, "PodRestarts"], [local.c.prefix, "HPADesiredReplicas"]], period = 60 } },
      { type = "metric", x = 0, y = 12, width = 12, height = 6, properties = { region = local.c.region, title = "MySQL replication lag / connections", metrics = [[local.c.prefix, "ReplicationLag", "Role", "replica"], [local.c.prefix, "Connections", "Role", "primary"], [local.c.prefix, "Connections", "Role", "replica"]], period = 60 } },
      { type = "metric", x = 12, y = 12, width = 12, height = 6, properties = { region = local.c.region, title = "MySQL data disk (%)", metrics = [[local.c.prefix, "DiskUsed", "Role", "primary"], [local.c.prefix, "DiskUsed", "Role", "replica"]], period = 60 } }
    ]
  })
}
