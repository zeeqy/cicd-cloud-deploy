# cicd-cloud-deploy

**A production-style CI/CD pipeline on AWS for an ML fraud-scoring API: Terraform, GitHub OIDC (no stored keys), staging → manual approval → prod, smoke tests with automatic rollback, designed to run at about US$0/month.**

[![CI](https://github.com/zeeqy/cicd-cloud-deploy/actions/workflows/ci.yml/badge.svg)](https://github.com/zeeqy/cicd-cloud-deploy/actions/workflows/ci.yml)

> **Status: built and tested, not deployed yet.** The Terraform, the pipeline, the deploy/rollback scripts and the 34 tests are complete. The CI half (lint, tests, `terraform fmt` + `validate`, Docker build, container smoke test, Trivy scan) runs on every push with no AWS account. The live deploy has not run yet because it needs an AWS account (Free plan), so there is no public URL. Until the AWS role exists, the deploy jobs in `deploy.yml` are **skipped**, not failed.

```mermaid
flowchart LR
    PR[PR] --> CI[lint · tests · terraform validate · build · smoke · Trivy]
    M[merge to main] --> B[build + scan + push to ECR] --> S[staging<br/>smoke test] --> G{{approve}} --> P[prod<br/>smoke test]
    S -. fail .-> RS[auto-rollback]
    P -. fail .-> RP[auto-rollback]
```

<!-- Screenshot of the Actions run with the approval gate + CloudWatch dashboard goes here after the first deploy: docs/pipeline.png -->

## Problem
A model in a notebook, or a container on a laptop, isn't a service. This project takes the [fraud-detection-api](https://github.com/zeeqy/fraud-detection-api) (LightGBM on PaySim e-wallet transactions, SHAP reasons per decision) and ships it the way a fintech team would. Every change is tested and scanned. It goes to staging first, a human approves prod, and a bad deploy undoes itself.

## What it does
- **PR checks** (`ci.yml`): ruff, 34 pytest tests, `terraform fmt` + `validate`, Docker build, smoke test of the running container, Trivy scan (fails on fixable HIGH/CRITICAL).
- **Deploy** (`deploy.yml`, on merge to main): push image to ECR → publish an immutable Lambda version → move the `staging` alias → smoke test → **manual approval** (GitHub environment `production`) → move `prod` to *the same version* → smoke test.
- **Auto-rollback:** if a smoke test fails, the alias goes back to the previous version within seconds (`scripts/deploy.sh`, tested in `app/tests/test_deploy_script.py`).
- **No AWS keys in GitHub:** jobs assume an IAM role via OIDC, trusted only for `main` and the two deploy environments.
- **Model versioning:** the model lives in S3 under `models/<version>/` with a sha256. `MODEL_VERSION` picks one, the API checks the hash before unpickling, and `/health` reports which model is live.
- **Observability:** CloudWatch logs (7-day retention), a dashboard (invocations, errors, p95 duration, API 5xx, recent errors) and alarms on prod errors and 5xx that email via SNS.
- **Cost guardrails:** US$1 budget alarm, API throttling, ECR lifecycle rule, one-command teardown.

## Stack
Python 3.12 · FastAPI · LightGBM · SHAP · Docker · AWS Lambda (container image) + Lambda Web Adapter · API Gateway HTTP API · ECR · S3 · CloudWatch · SNS · Budgets · IAM OIDC · Terraform 1.10+ (S3 backend, native locking) · GitHub Actions · Trivy · uv · ruff · pytest

Architecture and the full diagrams: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md). Why Lambda over EC2, and every other choice: [docs/DECISIONS.md](docs/DECISIONS.md).

## Data
PaySim synthetic mobile-money transactions (Kaggle). The model is trained in the [fraud-detection-api](https://github.com/zeeqy/fraud-detection-api) repo, and this repo serves a copy of it (`app/models/model.joblib`, version in `MODEL_VERSION`).

## How to run

**Locally (no AWS):**
```bash
cd app && uv sync --group dev && uv run pytest -q
docker build -t fraud-api app && docker run -p 8000:8000 fraud-api
python scripts/smoke_test.py http://localhost:8000
```

**On AWS** (needs an AWS account, AWS CLI, Terraform ≥ 1.10, Docker, `gh`):
1. `aws login` (or `aws configure`), using region `ap-southeast-5`.
2. Copy `infra/bootstrap/terraform.tfvars.example` and `infra/main/terraform.tfvars.example` to `terraform.tfvars`, and set your email in both.
3. `scripts/first_deploy.sh`: creates the budget alarm and state bucket, then ECR, pushes a first image and the model, applies the rest and sets the GitHub repo variables.
4. GitHub → Settings → Environments: create `staging` and `production`, and give `production` yourself as a **required reviewer**.
5. Confirm the two AWS emails (budget alerts, SNS alarm subscription).
6. Push to main and watch the Actions tab.

**Tear down:** `scripts/teardown.sh` ([docs/TEARDOWN.md](docs/TEARDOWN.md)).

## Limitations
- **Cold start:** the first request after idle takes several seconds (pandas + LightGBM + SHAP). The smoke test waits it out. A real service would pay for provisioned concurrency or slim down the runtime.
- **Not deployed yet:** no AWS account so far, so the AWS half (ECR push, Lambda aliases, rollback against real AWS) is tested only with a mocked AWS CLI (`app/tests/test_deploy_script.py`). Once deployed, an AWS Free plan account is suspended after 6 months, so any live URL would be temporary. The pipeline and Terraform are the deliverable.
- **No auth on the API.** It's a public demo, protected only by throttling. Real use would need API keys or a JWT authorizer.
- **Single account:** staging and prod are aliases in one account. Real teams separate environments by AWS account.
- **The model is synthetic-data trained** (PaySim). This project is about delivery, not model quality.
- **No Terraform plan/apply in CI.** Infra changes are applied from a laptop. The next step would be `terraform plan` on PRs with a read-only role.
