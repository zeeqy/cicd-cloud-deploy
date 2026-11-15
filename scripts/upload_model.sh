#!/usr/bin/env bash
# Upload app/models/model.joblib as models/<VERSION>/ in the model bucket, with its sha256.
# Idempotent: an existing version is never overwritten (versions are immutable).
# Usage: scripts/upload_model.sh <bucket> <version>
set -euo pipefail
bucket=$1 version=$2
key="models/${version}/model.joblib"
src="$(dirname "$0")/../app/models/model.joblib"

if aws s3api head-object --bucket "$bucket" --key "$key" >/dev/null 2>&1; then
  echo "s3://$bucket/$key already exists, skipping"
  exit 0
fi
sha=$( (sha256sum "$src" 2>/dev/null || shasum -a 256 "$src") | cut -d' ' -f1)
aws s3 cp "$src" "s3://$bucket/$key"
printf '%s  model.joblib\n' "$sha" | aws s3 cp - "s3://$bucket/$key.sha256"
echo "uploaded $key ($sha)"
