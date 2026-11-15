# Model artifacts: models/<version>/model.joblib + model.joblib.sha256, uploaded by
# scripts/upload_model.sh. Versioned objects are never overwritten, so any old version can be
# redeployed by changing MODEL_VERSION.
resource "aws_s3_bucket" "models" {
  bucket        = "${local.name}-models-${local.account_id}"
  force_destroy = true
}

resource "aws_s3_bucket_public_access_block" "models" {
  bucket                  = aws_s3_bucket.models.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "models" {
  bucket = aws_s3_bucket.models.id
  rule {
    apply_server_side_encryption_by_default { sse_algorithm = "AES256" }
  }
}
