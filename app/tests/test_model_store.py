import io
import shutil
from pathlib import Path

import pytest

from api.model_loader import FraudModel
from api.model_store import DEFAULT_PATH, model_key, resolve_model_path, sha256_file


class FakeS3:
    """Stands in for boto3's S3 client: serves one local file as the model object."""

    def __init__(self, src: Path, digest: str):
        self.src, self.digest, self.calls = src, digest, []

    def download_file(self, bucket, key, dest):
        self.calls.append((bucket, key))
        shutil.copy(self.src, dest)

    def get_object(self, Bucket, Key):
        return {"Body": io.BytesIO(f"{self.digest}  model.joblib\n".encode())}


def test_local_path_when_no_bucket():
    path, version = resolve_model_path(env={})  # no S3 config: use the bundled file
    assert path == DEFAULT_PATH and version is None


def test_downloads_requested_version(tmp_path, monkeypatch):
    monkeypatch.setattr("api.model_store.CACHE_DIR", tmp_path)
    s3 = FakeS3(DEFAULT_PATH, sha256_file(DEFAULT_PATH))
    env = {"MODEL_BUCKET": "b", "MODEL_VERSION": "v1"}
    from api import model_store

    path, version = model_store.resolve_model_path(env=env, s3=s3)
    assert version == "v1" and path.exists()
    assert s3.calls == [("b", model_key("v1"))]


def test_bad_checksum_is_rejected_and_deleted(tmp_path, monkeypatch):
    monkeypatch.setattr("api.model_store.CACHE_DIR", tmp_path)
    from api import model_store

    with pytest.raises(ValueError, match="checksum"):
        model_store.resolve_model_path(
            env={"MODEL_BUCKET": "b", "MODEL_VERSION": "v1"}, s3=FakeS3(DEFAULT_PATH, "0" * 64)
        )
    assert not (tmp_path / "v1" / "model.joblib").exists()


def test_bucket_without_version_fails():
    with pytest.raises(ValueError, match="MODEL_VERSION"):
        resolve_model_path(env={"MODEL_BUCKET": "b"})


def test_version_mismatch_is_rejected(monkeypatch):
    monkeypatch.setenv("MODEL_VERSION", "not-the-real-version")
    with pytest.raises(ValueError, match="config asked for"):
        FraudModel()


def test_model_version_file_matches_bundled_model():
    """MODEL_VERSION at the repo root drives deploys; it must match the shipped model."""
    pinned = (Path(__file__).resolve().parents[2] / "MODEL_VERSION").read_text().strip()
    assert FraudModel().version == pinned
