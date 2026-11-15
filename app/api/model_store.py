"""Find the model file to load: a local path, or a versioned artifact in S3.

Config (environment variables):
  MODEL_BUCKET   S3 bucket with models/<version>/model.joblib (+ .sha256). Unset = local file.
  MODEL_VERSION  which version to load from S3. Required when MODEL_BUCKET is set.
  MODEL_PATH     local file to load when MODEL_BUCKET is unset.
"""

from __future__ import annotations

import hashlib
import os
from pathlib import Path

DEFAULT_PATH = Path(__file__).resolve().parents[1] / "models" / "model.joblib"
CACHE_DIR = Path(os.getenv("MODEL_CACHE_DIR", "/tmp/models"))  # /tmp is Lambda's only writable dir


def model_key(version: str) -> str:
    return f"models/{version}/model.joblib"


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def download_model(bucket: str, version: str, s3=None, cache_dir: Path = CACHE_DIR) -> Path:
    """Download one model version and check its checksum before anyone unpickles it."""
    if s3 is None:
        import boto3  # only needed in the cloud; keeps local runs and tests free of AWS

        s3 = boto3.client("s3")
    key = model_key(version)
    dest = cache_dir / version / "model.joblib"
    dest.parent.mkdir(parents=True, exist_ok=True)
    s3.download_file(bucket, key, str(dest))
    expected = s3.get_object(Bucket=bucket, Key=key + ".sha256")["Body"].read().decode().split()[0]
    actual = sha256_file(dest)
    if actual != expected:
        dest.unlink(missing_ok=True)
        raise ValueError(f"checksum mismatch for s3://{bucket}/{key}")
    return dest


def resolve_model_path(env: dict | None = None, s3=None) -> tuple[Path, str | None]:
    """Return (path to load, version the config asked for or None)."""
    env = os.environ if env is None else env
    bucket = env.get("MODEL_BUCKET")
    if bucket:
        version = env.get("MODEL_VERSION")
        if not version:
            raise ValueError("MODEL_VERSION must be set when MODEL_BUCKET is set")
        return download_model(bucket, version, s3=s3), version
    return Path(env.get("MODEL_PATH") or DEFAULT_PATH), env.get("MODEL_VERSION")
