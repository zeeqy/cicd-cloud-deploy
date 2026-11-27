# DEMO: 05 cicd-cloud-deploy (60 to 90 s)

Two versions of the same video. Record **Today** now. Shots marked **[after AWS]** need a real deploy and replace or follow the matching Today shot later.

**Hook (on camera or over the repo page, ~5 s):**
"A model on a laptop isn't a service. This pipeline takes my fraud-scoring API and ships it to AWS the way a fintech team would: tested, scanned, staged, approved, and able to undo itself."

## Shots

1. **The pipeline as code (~15 s).**
   *Screen:* `.github/workflows/deploy.yml` in the editor, scroll test → build → staging → prod. Pause on `environment: production` and on `if: vars.AWS_ROLE_ARN != ''`.
   *Say:* "Merge to main runs tests, builds and scans the image, deploys to staging, then waits for my approval before prod. Prod gets the exact Lambda version staging passed. Until the AWS role exists, these deploy jobs skip instead of failing."

2. **CI going green on GitHub (~15 s).**
   *Screen:* GitHub Actions tab, a CI run: test, terraform, image jobs all green. Open the image job and show the smoke test and the Trivy step.
   *Say:* "Every push gets ruff, 34 tests, terraform fmt and validate, a Docker build, a smoke test of the running container, and a Trivy scan that fails on fixable HIGH or CRITICAL CVEs. None of this needs AWS."

3. **Rollback, proven in a test (~15 s).**
   *Screen:* terminal, `cd app && uv run pytest -q tests/test_deploy_script.py -v`, then `scripts/deploy.sh` around the rollback lines.
   *Say:* "The deploy script records the current version before moving the alias. If the smoke test fails, it points the alias back. This test runs the real bash script against a fake AWS CLI and a fake API, healthy and broken."

4. **No keys in GitHub (~10 s).**
   *Screen:* `infra/main/iam_github.tf`, highlight the `sub` conditions (`ref:refs/heads/main`, `environment:staging`, `environment:production`).
   *Say:* "GitHub logs into AWS with OIDC. The role only trusts main and the two deploy environments, so a pull request from a fork can never get credentials."

5. **Infrastructure checked without an account (~10 s).**
   *Screen:* terminal, `terraform fmt -check -recursive infra` then `terraform -chdir=infra/main validate` → "Success! The configuration is valid."
   *Say:* "33 Terraform resources across two stacks: ECR, Lambda with staging and prod aliases, two HTTP APIs, the OIDC role, model bucket, dashboard and alarms, and a one-dollar budget alarm."
   **[after AWS]** replace with `terraform plan` output (resource count, no changes after apply).

6. **[after AWS] The approval gate and the live API (~15 s).**
   *Screen:* a Deploy run paused at "Waiting for review" on `production`, click Approve, prod job goes green. Then `curl $PROD_URL/health` showing the model version `202611121422` and the Lambda version.
   *Say:* "Staging passed its smoke test, so I approve prod. Health reports which model and which Lambda version are live."
   **Today:** skip this shot, or show the Deploy run with build, staging and prod marked *skipped*.

**Closing line (~5 s):**
Today: "Everything except the live deploy runs on GitHub right now. Opening an AWS Free plan account and running one script turns it on."
After AWS: "Built for about zero dollars a month, and torn down with one command."
