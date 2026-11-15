#!/usr/bin/env bash
# One-time setup, run from the repo root after `aws configure` (or `aws login`).
#   1. bootstrap: budget alarm + Terraform state bucket (local state)
#   2. main stack, in two steps: ECR first, push a "bootstrap" image, then everything else
#      (a Lambda function can't be created until its image exists)
#   3. copy Terraform outputs into GitHub repo variables
set -euo pipefail
cd "$(dirname "$0")/.."
for f in infra/bootstrap/terraform.tfvars infra/main/terraform.tfvars; do
  [ -f "$f" ] || { echo "missing $f (copy $f.example and set your email)"; exit 1; }
done

echo "== 1/4 bootstrap (budget + state bucket)"
terraform -chdir=infra/bootstrap init -input=false
terraform -chdir=infra/bootstrap apply
terraform -chdir=infra/bootstrap output -raw backend_config > infra/main/backend.hcl

echo "== 2/4 ECR repository"
terraform -chdir=infra/main init -input=false -backend-config=backend.hcl
terraform -chdir=infra/main apply -target=aws_ecr_repository_policy.lambda_pull \
  -target=aws_ecr_lifecycle_policy.api -target=aws_s3_bucket.models

echo "== 3/4 push bootstrap image + model"
repo=$(terraform -chdir=infra/main state show -no-color aws_ecr_repository.api | awk -F'"' '/repository_url/{print $2}')
bucket=$(terraform -chdir=infra/main state show -no-color aws_s3_bucket.models | awk -F'"' '/^ *bucket *=/{print $2}')
region=$(aws configure get region || echo ap-southeast-5)
aws ecr get-login-password --region "$region" | docker login --username AWS --password-stdin "${repo%%/*}"
docker buildx build --provenance=false --platform linux/amd64 --load -t "$repo:bootstrap" app
docker push "$repo:bootstrap"
scripts/upload_model.sh "$bucket" "$(cat MODEL_VERSION)"

echo "== 4/4 everything else"
terraform -chdir=infra/main apply
scripts/gh_vars.sh
terraform -chdir=infra/main output
