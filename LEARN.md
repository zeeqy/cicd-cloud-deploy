# LEARN: 05 cicd-cloud-deploy

## 1. What it does
It takes my fraud-scoring API (project 04) and deploys it to AWS Lambda through a GitHub Actions pipeline. Every pull request is linted, tested, built and security-scanned. Every merge goes to staging automatically and to prod only after I approve it. After each deploy a smoke test hits `/health` and `/predict`, and if it fails the deploy rolls itself back. All infrastructure is Terraform, GitHub logs into AWS without stored keys (OIDC), and it is designed to cost about US$0/month and be removed with one command. Status: the code, tests and CI are done and CI runs without AWS; the live deploy has not run yet because I don't have an AWS account yet.

## 2. Decisions
| Decision | Chosen | Alternative | Why |
|---|---|---|---|
| Hosting | Lambda container image + API Gateway HTTP API | EC2 free-tier instance + Docker | $0 when idle, no OS to patch, versions/aliases give staging and rollback for free. Cost: cold starts. |
| Running FastAPI on Lambda | Lambda Web Adapter extension | Mangum (ASGI adapter in code) | Same image runs locally and on Lambda, with no Lambda code in the app. |
| Environments | One function, `staging` + `prod` aliases | Two functions, or two accounts | Prod runs the exact version staging tested; rollback = move a pointer. Accounts are better isolation but more setup. |
| Terraform locking | S3 native lock file | S3 + DynamoDB table | Terraform ≥ 1.10 supports it, DynamoDB locking is deprecated, one fewer resource. |
| CI auth | GitHub OIDC → IAM role | Access keys in GitHub secrets | No long-lived secret to leak; trust limited to main + deploy environments. |
| Model delivery | S3 `models/<version>/` + sha256, picked by `MODEL_VERSION` | Model baked into image | Ship a model without a code change, see the live version on `/health`, verify integrity before unpickling. |
| Image registry | ECR | GHCR | Lambda can only pull from ECR. |
| Region | ap-southeast-5 (Malaysia) | ap-southeast-1 (Singapore) | Local latency and story; Singapore is the fallback. |
| Action pinning | Commit SHAs | Version tags | Tags can be moved by an attacker, SHAs can't. |
| Rollback trigger | Smoke test in the pipeline | CloudWatch alarm → CodeDeploy traffic shifting | Simple and visible; CodeDeploy canary is the next step up. |

## 3. Concepts to understand
- **CI vs CD.** CI checks every change automatically (lint, test, build, scan). CD ships changes that pass to an environment automatically. Here CD is automatic for staging and gated for prod ("continuous delivery", not "continuous deployment"). `.github/workflows/`
- **OIDC federation.** GitHub signs a short-lived token saying "repo X, branch main". AWS trusts GitHub's issuer and exchanges the token for 1-hour credentials on a role whose trust policy checks the `sub` claim. `infra/main/iam_github.tf`
- **Lambda versions and aliases.** Publishing freezes code + config as version N, which can't change. An alias is a named pointer to a version. Moving the pointer is the deploy, and moving it back is the rollback. `scripts/deploy.sh`, `infra/main/lambda.tf`
- **Cold start.** The first request to a new Lambda environment has to start the container and import libraries. SHAP + pandas make this slow. `AWS_LWA_ASYNC_INIT` lets init run past Lambda's 10 s limit. `app/Dockerfile`
- **Terraform state and locking.** State maps code to real resource IDs. Remote state lets CI and laptops share it, and the lock stops two applies at once. Bootstrap stays on local state because a bucket can't store its own state. `infra/bootstrap/`
- **`lifecycle.ignore_changes`.** This tells Terraform to stop correcting fields another tool owns (here the deploy script owns the image and model version), so `terraform apply` never reverts a deploy. `infra/main/lambda.tf`
- **Smoke test.** A few fast checks that the deployed thing basically works (health ok, right model and version, flags a known fraud). It's not a full test suite. It retries to ride out cold start. `scripts/smoke_test.py`
- **Container image scanning.** Trivy compares OS and Python packages against CVE databases. We fail only on HIGH/CRITICAL that have a fix available, since unfixable ones would just block every build. `ci.yml`
- **Pickle risk.** joblib files are pickles, and loading one can run arbitrary code. So we only load our own artifact and check its sha256 first. `app/api/model_store.py`
- **Least privilege.** The deploy role can push to one ECR repo, update one function and read/write one bucket prefix, nothing else. `infra/main/iam_github.tf`

## 4. Interview questions
1. **Why Lambda and not EC2 or ECS?** The traffic is spiky and tiny, so pay-per-request is about $0 while EC2 bills idle hours. Versions and aliases give me staging, promotion and rollback without building them. I'd move to ECS/Fargate if I needed steady low latency or long requests.
2. **How does GitHub deploy without AWS keys?** Through OIDC. The job requests a signed token, and AWS STS verifies it against GitHub's provider and the role's trust policy (repo, branch or environment), then returns 1-hour credentials. Nothing long-lived is stored anywhere.
3. **What stops a pull request from a fork deploying?** The role trust only accepts tokens whose subject is `main` or the `staging`/`production` environments, and the PR workflow doesn't request `id-token` permission.
4. **How does rollback work, and how fast is it?** Before moving an alias the script records the current version. If the smoke test fails, it points the alias back, which is near-instant because the old version is still published. No rebuild is needed.
5. **How do you know prod runs what staging tested?** Prod is moved to the same Lambda version number, which is immutable (image digest + env vars). The smoke test checks `/health` reports that exact version.
6. **How is the model versioned?** It's stored in S3 by version with a sha256. The repo's `MODEL_VERSION` file picks one, and the API downloads it on cold start, verifies the hash and refuses to start if the version inside the file doesn't match.
7. **What does this cost?** About $0. Lambda is inside its always-free tier, and the rest is pennies covered by sign-up credits. Guards: $1 budget alarm, API throttling, log retention and image cleanup.
8. **What's the weakest part?** Cold start (several seconds) and that infra changes aren't applied by CI. I'd add `terraform plan` on PRs and provisioned concurrency or a lighter runtime for real traffic.
9. **Why separate bootstrap and main Terraform?** The state bucket must exist before any stack can store state in it, and I don't want destroying the app to delete its own state.
10. **What would you change for a real fintech team?** Separate AWS accounts per environment, an authorizer on the API, canary traffic shifting with alarm-based rollback (CodeDeploy), Terraform plan/apply in CI, and audit logging (CloudTrail).

## 5. Weak spots and how to say them
- **"It's a demo-scale deployment."** Say: "Traffic is tiny, so I optimised for cost and a correct delivery process, not scale. Load testing and provisioned concurrency are the next steps."
- **"The model is trained on synthetic data."** Say: "This project is about delivery. The model comes from my fraud project, where I discuss PaySim's limits."
- **"Staging and prod share an account."** Say: "Good enough to show the promotion flow. In production I'd use separate accounts with AWS Organizations."
- **"Rollback is smoke-test-based, not metric-based."** Say: "It catches broken deploys, not slow regressions. A canary with alarm rollback would catch those."
- **"It hasn't actually been deployed."** Say it first, before they find it: "The CI half runs on GitHub on every push. The AWS half is written, validated with `terraform validate`, and the rollback logic is tested against a fake AWS CLI, but I haven't run it on a real account yet. That's one `first_deploy.sh` away once I open a Free plan account." Never claim a live URL until one exists.
- **"The live URL may be gone (after deploying)."** Say: "AWS Free plan accounts last 6 months. The repo, workflows and Terraform are the deliverable, and `first_deploy.sh` recreates it."

## 6. Resume bullets
- **[cloud]** Wrote the Terraform (remote S3 state, native locking) to run an ML fraud-scoring API on AWS Lambda (container image) behind API Gateway, with CloudWatch dashboards, alarms and a US$1 budget alarm, sized for ~US$0/month. (Change "Wrote" to "Deployed" only after the first real deploy.)
- **[SWE]** Built a GitHub Actions CI/CD pipeline (lint, 34 tests, Trivy image scan, staging → manual approval → prod) with smoke tests that roll a bad Lambda deploy back to the last good version, verified by tests against a mocked AWS CLI.
- **[cloud]** Removed long-lived AWS keys from CI by federating GitHub Actions with IAM via OIDC, restricting the least-privilege deploy role to the main branch and two protected environments.
- **[ML]** Added model versioning for an ML API: versioned artifacts in S3 with sha256 integrity checks before load, selected by config and reported on `/health`, so models ship without code changes.
