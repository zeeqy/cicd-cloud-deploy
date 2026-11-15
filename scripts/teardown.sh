#!/usr/bin/env bash
# Destroy everything this project created in AWS, so nothing can bill you.
# App stack first (it keeps its state in the bucket), then the state bucket and budget.
set -euo pipefail
cd "$(dirname "$0")/.."
terraform -chdir=infra/main destroy -auto-approve
terraform -chdir=infra/bootstrap destroy -auto-approve
rm -f infra/main/backend.hcl
echo "Done. Check the AWS Billing console shows no running resources."
