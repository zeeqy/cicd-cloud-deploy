#!/usr/bin/env bash
# Copy Terraform outputs into GitHub Actions repo variables (none are secrets).
set -euo pipefail
cd "$(dirname "$0")/.."
terraform -chdir=infra/main output -json github_variables \
  | "${PYTHON:-python3}" -c "import json,sys; [print(k, v) for k, v in json.load(sys.stdin).items()]" \
  | while read -r name value; do gh variable set "$name" --body "$value"; done
gh variable list
