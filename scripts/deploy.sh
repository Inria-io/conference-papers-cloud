#!/usr/bin/env bash
set -euo pipefail
# Run from repository root using current short-lived Learner Lab credentials.
export AWS_DEFAULT_REGION=us-east-1
export AWS_REGION=us-east-1
tag="${1:?immutable git SHA required}"
server="${SERVER_ID:?set SERVER_ID to Terraform output}"
bucket="${BUCKET:?set BUCKET to Terraform output}"
artifact="s3://$bucket/deploy/$tag.tar.gz"
archive=$(mktemp)
trap 'rm -f "$archive"' EXIT
tar -czf "$archive" kubernetes scripts/deploy-on-server.sh scripts/collect-metrics.py
aws s3 cp "$archive" "$artifact" --only-show-errors
# Use a fixed S3 path scoped to the project. No secrets are included in the command.
command="set -e; aws s3 cp '$artifact' /tmp/conference-bundle.tar.gz --only-show-errors; tar -xOzf /tmp/conference-bundle.tar.gz scripts/deploy-on-server.sh >/tmp/project-deploy.sh; bash /tmp/project-deploy.sh '$tag' '$artifact'"
params=$(python -c 'import json,sys; print(json.dumps({"commands":[sys.argv[1]]}))' "$command")
id=$(aws ssm send-command --instance-ids "$server" --document-name AWS-RunShellScript --timeout-seconds 900 --parameters "$params" --query Command.CommandId --output text)
for i in $(seq 1 90); do
  status=$(aws ssm get-command-invocation --command-id "$id" --instance-id "$server" --query Status --output text 2>/dev/null || true)
  case "$status" in
    Success) aws ssm get-command-invocation --command-id "$id" --instance-id "$server" --query StandardOutputContent --output text; exit 0;;
    Failed|Cancelled|TimedOut) aws ssm get-command-invocation --command-id "$id" --instance-id "$server" --query StandardErrorContent --output text; exit 1;;
  esac
  sleep 10
done
exit 1
