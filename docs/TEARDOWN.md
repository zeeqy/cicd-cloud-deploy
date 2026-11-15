# Teardown

One command, from the repo root (Git Bash on Windows):

```bash
scripts/teardown.sh
```

It runs `terraform destroy` on `infra/main` (Lambda, APIs, ECR **including images**, model bucket **including models**, IAM, alarms, dashboard, logs), then on `infra/bootstrap` (state bucket and budget). Both buckets and the ECR repo are set to `force_destroy`, so nothing is left behind half-deleted.

Afterwards:
1. AWS Billing console → **Bills**: nothing accruing for this month.
2. Optional: delete the GitHub repo variables (`gh variable list`, `gh variable delete NAME`). They hold no secrets and are useless once the role is gone.
3. Run it before the 6-month Free plan ends anyway. Expiry suspends the account rather than billing you, but a clean teardown is the habit to show.

If `destroy` fails part-way (e.g. you're logged out), run the script again: Terraform only removes what's still there.
