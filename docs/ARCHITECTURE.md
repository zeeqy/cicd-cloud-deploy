# Architecture

## Runtime

```mermaid
flowchart LR
    client([Client]) -->|HTTPS| apiS[API Gateway HTTP API<br/>fraud-api-staging]
    client -->|HTTPS| apiP[API Gateway HTTP API<br/>fraud-api-prod]
    apiS --> aS[Lambda alias: staging]
    apiP --> aP[Lambda alias: prod]
    aS --> vN[Version N<br/>image + MODEL_VERSION]
    aP --> vM[Version M]
    subgraph image [Container image]
      lwa[Lambda Web Adapter] --> uv[uvicorn + FastAPI]
    end
    vN -.runs.-> image
    uv -->|cold start: get model + sha256| s3[(S3 models/&lt;version&gt;/)]
    ecr[(ECR)] -.image.-> vN
    uv -->|stdout| logs[CloudWatch Logs]
    logs --> dash[Dashboard]
    aP --> alarm[Alarms: Lambda errors, API 5xx] --> sns[SNS email]
```

## Pipeline

```mermaid
flowchart TB
    pr[Pull request] --> ci[ci.yml: ruff, pytest, terraform validate,<br/>docker build, local smoke test, Trivy]
    merge[Merge to main] --> t[test]
    t --> b[build: docker build, Trivy, push to ECR,<br/>upload model if new]
    b --> st[staging: publish Lambda version N,<br/>move staging alias, smoke test]
    st -->|fail| rbS[roll staging back to previous version]
    st -->|pass| gate{{Manual approval<br/>GitHub environment 'production'}}
    gate --> pd[prod: move prod alias to N, smoke test]
    pd -->|fail| rbP[roll prod back to previous version]
    gh[GitHub OIDC token] -.AssumeRoleWithWebIdentity.-> role[IAM role fraud-api-github-deploy]
    role -.short-lived creds.-> b & st & pd
```

## Terraform layout

| Stack | State | Creates |
|---|---|---|
| `infra/bootstrap` | local | Budget alarm (US$1), S3 state bucket |
| `infra/main` | S3 (native lock file) | ECR, model bucket, Lambda + aliases, 2 HTTP APIs, OIDC provider + deploy role, logs, dashboard, alarms, SNS |

Who owns what: Terraform owns all infrastructure. The deploy workflow owns only the function's image, its `MODEL_VERSION` and which version each alias points at. Terraform ignores those fields (`lifecycle.ignore_changes`), so the two never fight.
