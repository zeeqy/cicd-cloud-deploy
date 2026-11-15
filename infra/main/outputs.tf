output "staging_url" {
  value = aws_apigatewayv2_stage.env["staging"].invoke_url
}

output "prod_url" {
  value = aws_apigatewayv2_stage.env["prod"].invoke_url
}

output "dashboard_url" {
  value = "https://${var.region}.console.aws.amazon.com/cloudwatch/home?region=${var.region}#dashboards/dashboard/${local.name}"
}

# `make gh-vars` copies these into GitHub repo variables (not secrets: none of them is secret).
output "github_variables" {
  value = {
    AWS_REGION         = var.region
    AWS_ROLE_ARN       = aws_iam_role.github_deploy.arn
    ECR_REPOSITORY_URL = aws_ecr_repository.api.repository_url
    LAMBDA_FUNCTION    = aws_lambda_function.api.function_name
    MODEL_BUCKET       = aws_s3_bucket.models.bucket
    STAGING_URL        = aws_apigatewayv2_stage.env["staging"].invoke_url
    PROD_URL           = aws_apigatewayv2_stage.env["prod"].invoke_url
  }
}
