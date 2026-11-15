#!/usr/bin/env bash
# Point a Lambda alias at a version, smoke test it, and roll back if the test fails.
#
#   scripts/deploy.sh publish <image_uri> <model_version>   -> prints new version number
#   scripts/deploy.sh promote <alias> <version> <url> <model_version>
#
# Needs: LAMBDA_FUNCTION, MODEL_BUCKET in the environment; AWS credentials.
set -euo pipefail
fn=${LAMBDA_FUNCTION:?}
here=$(dirname "$0")

publish() {
  local image=$1 model=$2
  aws lambda update-function-code --function-name "$fn" --image-uri "$image" >/dev/null
  aws lambda wait function-updated-v2 --function-name "$fn"
  aws lambda update-function-configuration --function-name "$fn" \
    --environment "Variables={MODEL_BUCKET=${MODEL_BUCKET:?},MODEL_VERSION=$model}" >/dev/null
  aws lambda wait function-updated-v2 --function-name "$fn"
  # A published version freezes image + env vars, so "version N" always means the same thing.
  aws lambda publish-version --function-name "$fn" \
    --description "image=${image##*:} model=$model" --query Version --output text
}

promote() {
  local alias=$1 version=$2 url=$3 model=$4 previous
  previous=$(aws lambda get-alias --function-name "$fn" --name "$alias" --query FunctionVersion --output text)
  echo "$alias: version $previous -> $version"
  aws lambda update-alias --function-name "$fn" --name "$alias" --function-version "$version" >/dev/null

  if "${PYTHON:-python3}" "$here/smoke_test.py" "$url" --model-version "$model" --function-version "$version" \
    --timeout "${SMOKE_TIMEOUT:-120}"; then
    echo "$alias now serves version $version"
  else
    echo "::error::smoke test failed on $alias, rolling back to version $previous"
    aws lambda update-alias --function-name "$fn" --name "$alias" --function-version "$previous" >/dev/null
    "${PYTHON:-python3}" "$here/smoke_test.py" "$url" --function-version "$previous" --timeout "${SMOKE_TIMEOUT:-60}" \
      || echo "::warning::previous version $previous also fails its smoke test"
    exit 1
  fi
}

cmd=$1; shift
"$cmd" "$@"
