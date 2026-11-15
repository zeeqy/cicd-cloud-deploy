# Decisions

## 1. Hosting: Lambda container image + API Gateway (chosen) vs EC2 free-tier instance

| | Lambda + HTTP API | EC2 (t3.micro / t4g.micro) + Docker |
|---|---|---|
| Cost when idle | $0: billed per request and ms | Billed every hour it runs, used or not |
| Free allowance | Lambda's always-free 1M requests + 400k GB-seconds a month; API Gateway and ECR use the sign-up credits | 750 hours/month comes out of the credits; easy to forget a running instance |
| Ops work | No OS to patch, scales to zero and up | Patch the OS, install Docker, open ports, add a load balancer or Elastic IP for a stable URL |
| Staged deploys | Built in: immutable *versions* + *aliases* (`staging`, `prod`). Promote and roll back by moving a pointer | Have to build it: two instances, or blue/green containers behind a proxy |
| Cold start | 5-15 s on the first request after idle (pandas + LightGBM + SHAP import) | None; the process stays warm |
| Limits | 29 s request timeout, 10 GB image, read-only filesystem except `/tmp` | Whatever the instance can do |

**Why Lambda:** a portfolio demo gets a few hundred requests a month and sits idle the rest of the time, so pay-per-request is about $0. EC2 also burns credits while idle. Versions and aliases give staging, prod, promotion and rollback without extra infrastructure. The cost is a cold start. I accept it for a demo and would fix it with provisioned concurrency (paid) or a smaller model runtime if this were real.

**How the same image runs in both places:** the [AWS Lambda Web Adapter](https://github.com/awslabs/aws-lambda-web-adapter) is a Lambda extension copied into the image. On Lambda it turns invoke events into plain HTTP calls to uvicorn. Locally it never starts, so `docker run` behaves like the original project. The FastAPI code has no Lambda-specific handler.

## 2. AWS account terms (checked 2026-11-16, aws.amazon.com/free/free-tier-faqs)

- New accounts start on the **Free plan**: US$100 credit at sign-up, plus up to US$100 more for finishing starter activities. Most sign-ups need no payment method.
- The Free plan ends after **6 months or when the credits run out**, whichever comes first. It can't be extended.
- When it ends, AWS **suspends the account**, keeps data for 90 days, then deletes everything unless you upgrade to the Paid plan. Nothing bills automatically on the Free plan.
- Always-free offers (Lambda among them) still apply. Usage above them is paid from credits.

So the live demo has a 6-month lifespan unless I upgrade, and the Terraform plus pipeline is the lasting part. `scripts/teardown.sh` removes everything well before then.

**Expected monthly cost: US$0** (all usage inside always-free limits or covered by credits). Guards: a US$1 budget alarm, API throttling (5 req/s, burst 10), 7-day log retention, ECR keeps the last 3 images.

## 3. Terraform state: S3 with native locking (chosen) vs S3 + DynamoDB

Since Terraform 1.10, the S3 backend can lock by writing a lock file next to the state (`use_lockfile = true`). The DynamoDB table that used to do this job is now deprecated in the S3 backend docs. One bucket instead of a bucket plus a table means one fewer resource to pay for, secure and tear down. The bucket is versioned (recover a bad state), encrypted, blocks public access and expires old versions after 30 days.

The bucket can't hold its own state, so `infra/bootstrap` (bucket + budget) uses local state. `infra/main` (everything else) uses the bucket.

## 4. CI auth: GitHub OIDC (chosen) vs access keys in GitHub secrets

GitHub issues each job a signed token. AWS trusts GitHub's OIDC provider and swaps the token for 1-hour credentials on one IAM role. No long-lived key exists to leak. The trust policy accepts only `main` and the `staging` / `production` environments, so pull requests (including from forks) can never get AWS credentials. Permissions are scoped to this one ECR repo, Lambda function and model bucket.

## 5. Promotion model: one function, two aliases (chosen) vs two functions

Each deploy publishes a **Lambda version**: an immutable snapshot of image + environment variables. `staging` moves to it first. After the manual approval, `prod` moves to *the same version number*, so prod runs exactly the bytes staging tested, never a rebuild. Rollback means pointing the alias back at the previous version, which is near-instant and needs no rebuild.

Trade-off: both environments share function settings (memory, timeout, IAM role). Separate functions would let staging differ, which I don't need here.

Caveat: ECR's lifecycle rule keeps the last 3 images. A Lambda version whose image was deleted can't run, so rollback reaches back about 2 deploys. That's enough for "the last deploy broke".

## 6. Model versioning: S3 artifact + `MODEL_VERSION` (chosen) vs model baked into the image

The model lives at `s3://<bucket>/models/<version>/model.joblib`, next to a `.sha256` file. The `MODEL_VERSION` file in the repo is the config, and the deploy sets it as a Lambda environment variable. At cold start the API downloads that version to `/tmp`, **checks the sha256 before unpickling** (joblib is pickle, and loading a tampered file runs code), and refuses to start if the file's internal version doesn't match the config.

This means you can ship a new model without changing code, see the active model version on `/health`, and redeploy an old model by changing one line. The image still carries a copy of the model as the local/test fallback.

## 7. Region: ap-southeast-5 (Malaysia)

It's closest to Malaysian users, and every service used here (Lambda, ECR, HTTP API, S3, CloudWatch, SNS, Budgets) is a core service. If the Free plan blocks something there, set `region = "ap-southeast-1"` in both tfvars files.

## 8. Supply chain

Third-party GitHub Actions are pinned to commit SHAs, not tags, because a moved tag can't change what runs. The base image runs `apt-get upgrade` and Trivy fails the build on fixable HIGH/CRITICAL CVEs. ECR also scans on push. ECR tags are immutable.
