# 05 CI/CD Cloud Deployment

Take the Fraud Detection API (project 04, `../../02-machine-learning/04-fraud-detection-api`) and give it a production-style pipeline on AWS.
Tracks shown: cloud, SWE/DevOps, MLOps. Also prep for AWS Cloud Practitioner.

## Rules
- AWS free tier only. Before creating anything, tell me the expected monthly cost. Set up an AWS Budget alarm (e.g. USD 1) first.
- No long-lived AWS keys in GitHub: use GitHub OIDC + IAM role.
- All infra in Terraform with remote state (S3 + DynamoDB lock, or explain a cheaper option).

## Pipeline (GitHub Actions)
1. On PR: lint (ruff), tests, Docker build, Trivy image scan.
2. On merge to main: build + push image to ECR (or GHCR), deploy to staging.
3. Manual approval: promote to prod.
4. Smoke test `/health` after deploy, auto-rollback on failure.

## Hosting
Pick the cheapest sensible option and justify it: EC2 free-tier instance with Docker, or Lambda container image + API Gateway. Compare both in `docs/DECISIONS.md`.

## Extras
- CloudWatch logs + basic dashboard and alarm.
- Model versioning: model artifact in S3, API loads version from config.
- `docs/ARCHITECTURE.md` with Mermaid diagram.
- `docs/TEARDOWN.md`: one command to destroy everything so I don't get billed.

## Before starting (v2 note)
AWS needs a credit/debit card and its free tier terms for new accounts have changed over time. Look up the current terms first and tell me exactly what is free, for how long, and what happens after. If I don't want to add a card, do the same pipeline on a no-card or always-free alternative and keep the Terraform + OIDC + staged deploy design.
