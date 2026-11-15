resource "aws_sns_topic" "alerts" {
  name = "${local.name}-alerts"
}

resource "aws_sns_topic_subscription" "email" {
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email # AWS emails a confirmation link first
}

# Prod Lambda errors (unhandled exceptions, timeouts) in any 5-minute window.
resource "aws_cloudwatch_metric_alarm" "prod_errors" {
  alarm_name          = "${local.name}-prod-lambda-errors"
  namespace           = "AWS/Lambda"
  metric_name         = "Errors"
  dimensions          = { FunctionName = aws_lambda_function.api.function_name, Resource = "${aws_lambda_function.api.function_name}:prod" }
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
}

# Prod API 5xx responses (includes the 503 the API returns if the model failed to load).
resource "aws_cloudwatch_metric_alarm" "prod_5xx" {
  alarm_name          = "${local.name}-prod-api-5xx"
  namespace           = "AWS/ApiGateway"
  metric_name         = "5xx"
  dimensions          = { ApiId = aws_apigatewayv2_api.env["prod"].id, Stage = "$default" }
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 5
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
}

resource "aws_cloudwatch_dashboard" "api" {
  dashboard_name = local.name
  dashboard_body = jsonencode({
    widgets = [
      {
        type = "metric", x = 0, y = 0, width = 12, height = 6
        properties = {
          title  = "Lambda invocations and errors by alias"
          region = var.region
          stat   = "Sum"
          period = 300
          metrics = flatten([for env in local.environments : [
            ["AWS/Lambda", "Invocations", "FunctionName", local.name, "Resource", "${local.name}:${env}", { label = "${env} invocations" }],
            ["AWS/Lambda", "Errors", "FunctionName", local.name, "Resource", "${local.name}:${env}", { label = "${env} errors" }],
          ]])
        }
      },
      {
        type = "metric", x = 12, y = 0, width = 12, height = 6
        properties = {
          title  = "Lambda duration p95 (ms)"
          region = var.region
          stat   = "p95"
          period = 300
          metrics = [for env in local.environments :
            ["AWS/Lambda", "Duration", "FunctionName", local.name, "Resource", "${local.name}:${env}", { label = env }]
          ]
        }
      },
      {
        type = "metric", x = 0, y = 6, width = 12, height = 6
        properties = {
          title  = "API requests and 5xx"
          region = var.region
          stat   = "Sum"
          period = 300
          metrics = flatten([for env in local.environments : [
            ["AWS/ApiGateway", "Count", "ApiId", aws_apigatewayv2_api.env[env].id, "Stage", "$default", { label = "${env} requests" }],
            ["AWS/ApiGateway", "5xx", "ApiId", aws_apigatewayv2_api.env[env].id, "Stage", "$default", { label = "${env} 5xx" }],
          ]])
        }
      },
      {
        type = "log", x = 12, y = 6, width = 12, height = 6
        properties = {
          title  = "Recent errors"
          region = var.region
          query  = "SOURCE '${aws_cloudwatch_log_group.lambda.name}' | fields @timestamp, @message | filter @message like /(?i)error|exception/ | sort @timestamp desc | limit 20"
        }
      },
    ]
  })
}
