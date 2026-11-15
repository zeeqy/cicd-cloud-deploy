# One HTTP API per environment, each wired to its Lambda alias.
resource "aws_apigatewayv2_api" "env" {
  for_each      = local.environments
  name          = "${local.name}-${each.key}"
  protocol_type = "HTTP"
}

resource "aws_apigatewayv2_integration" "env" {
  for_each               = local.environments
  api_id                 = aws_apigatewayv2_api.env[each.key].id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_alias.env[each.key].invoke_arn
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "env" {
  for_each  = local.environments
  api_id    = aws_apigatewayv2_api.env[each.key].id
  route_key = "$default"
  target    = "integrations/${aws_apigatewayv2_integration.env[each.key].id}"
}

resource "aws_apigatewayv2_stage" "env" {
  for_each    = local.environments
  api_id      = aws_apigatewayv2_api.env[each.key].id
  name        = "$default"
  auto_deploy = true

  # Throttle a public demo so a script hammering it can't run up a bill.
  default_route_settings {
    throttling_burst_limit = 10
    throttling_rate_limit  = 5
  }
}

resource "aws_lambda_permission" "apigw" {
  for_each      = local.environments
  statement_id  = "AllowApiGateway-${each.key}"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.api.function_name
  qualifier     = aws_lambda_alias.env[each.key].name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.env[each.key].execution_arn}/*/*"
}
