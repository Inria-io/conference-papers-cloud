# Operator runbook

## Before deployment

Check balance in Learner Lab. Use current temporary credentials in your local AWS CLI profile only. Do not capture credentials in evidence. The project adds hourly resources; stop promptly after tests. The project prefix is `ci-kalalo-inriaaltje-3388`.

After applying Terraform with `enable_compute=true`, obtain outputs:
```bash
export SERVER_ID=$(terraform -chdir=terraform output -raw server_id)
export BUCKET=$(terraform -chdir=terraform output -raw bucket)
export REPOSITORY=$(terraform -chdir=terraform output -raw repository_url)
export ENDPOINT=$(terraform -chdir=terraform output -raw endpoint)
export AWS_DEFAULT_REGION=us-east-1
TAG=$(git rev-parse HEAD)
docker build -t conference-papers:$TAG .
docker tag conference-papers:$TAG "$REPOSITORY:$TAG"
aws ecr get-login-password | docker login --username AWS --password-stdin "${REPOSITORY%%/*}"
docker push "$REPOSITORY:$TAG"
bash scripts/deploy.sh "$TAG"
curl -k "$ENDPOINT/readyz"
```
If ECR already has the immutable SHA, reuse it rather than overwrite. Monitor cloud-init via SSM `sudo tail -n 100 /var/log/cloud-init-output.log`. The command must not show secret material.

## Validation checklist

1. Create two real conference paper records using POST /api/items. Upload a PDF, get the S3 redirect with curl -kI or curl -k -D -, then follow the signed link. Reuse it after 70 seconds and record HTTP status. Avoid sharing valid signed URLs in public evidence.
2. Confirm DB direct port inaccessible from internet and public tier. Record SG/NACL tables, subnet and route outputs. Never open public DB ingress for testing.
3. On K3s server using SSM: `sudo k3s kubectl get nodes -L topology.kubernetes.io/zone`; `sudo k3s kubectl -n conference get pods -o wide`; `sudo k3s kubectl -n conference get hpa`.
4. Run steady traffic test from the laptop: `python scripts/load-test.py "$ENDPOINT" --seconds 180 --rps 20 --output docs/evidence/steady.csv`. Adjust the constant rate until CPU target is exceeded. Record HPA, pods, ASG capacity, latency and request failures. Reduce to low traffic and wait for scale-in stabilization. In the same session record a baseline.
5. Start a continuous low-rate test; delete one application pod and verify the replacement comes up. Terminate only a project worker VM (tag Project=prefix, Name=prefix-k3s-agent) and verify the ASG replaces it.
6. Drain all workers in one zone while requests run. Prefer zone B so the single server and NAT remain available. Record limitations of a complete Zone A outage. Uncordon afterward and confirm replicas spread again.
7. Roll out a second git SHA and observe the request results. Use `sudo k3s kubectl -n conference rollout history deployment/conference-papers`; for rollback, `sudo k3s kubectl -n conference rollout undo deployment/conference-papers` and wait.
8. On each DB VM: inspect `sudo systemctl status mysql`, `sudo ss -tulpn`, `sudo mysql -e 'SHOW REPLICA STATUS\\G'` on replica. Capture replication status, excluding sensitive data. On primary test root local `CREATE USER 'weak_test'@'localhost' IDENTIFIED BY 'short'`; expected weak password rejection. Verify RW cannot CREATE and RO cannot INSERT using protected mysql client config files populated from SSM, then remove the files.
9. Verify backup timer, snapshot timer and retention. Make a test record, run `sudo systemctl start project-backup.service`, list S3 backup keys. Restore an actual dump into a fresh `restore_test` schema, count and compare records, record time and drop only the isolated test schema.
10. DB failover: write marker record and record its ID/time. Read replica status. Stop primary EC2 to fence it and record time; on replica use `sudo mysql -e 'STOP REPLICA; SET PERSIST super_read_only=OFF; SET PERSIST read_only=OFF;'`. On K3s server set the DB_URL in conference-config to the replica IP and change DB_HOST in /opt/conference/config.env, rollout restart deployment, wait for readiness, verify marker and write new record. Record data loss and downtime. Do not restart old primary as writable; a rejoin needs resynchronization from new primary.
11. Open CloudWatch dashboard and logs. Generate requests with unique x-request-id and replace placeholder in saved query. For alarm test, produce load over CPU threshold or induce a temporary unhealthy target during a controlled drill. Record ALARM and OK states, with timestamps; optionally subscribe your own email to the dedicated project SNS topic after authorization and confirm the subscription. Do not manufacture log or metrics evidence.
12. Exercise Terraform destroy/apply and time the process. Store test screenshots before teardown.

## Teardown

Use `terraform -chdir=terraform destroy -var enable_compute=true` only for this project state. S3 force_destroy deletes its objects and versions; ECR force_delete deletes its images. Back up evidence locally beforehand. The snapshot script creates snapshots outside Terraform; list only snapshots tagged with the project prefix and delete those after confirming no restore is needed. Verify project resources and costs in console. Check existing unrelated lab resources independently.

## Password rotation plan

Create a new application user with the same DML grants, put the new credential in SSM, revise Kubernetes secret and DB_URL, perform rolling update, test readiness and writes, then revoke the old account after existing sessions drain. During normal rotation keep both credentials live until cutover.

## CI credentials and configuration

Set GitHub Actions repository variables DEPLOY_ENABLED, PROJECT_BUCKET, K3S_SERVER_ID, ECR_REPOSITORY from Terraform outputs. Store session credentials as GitHub encrypted secrets AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY, AWS_SESSION_TOKEN. These temporary secrets expire. The deploy job runs only on main and requires the enabled flag; disable it before tearing down. For full AWS accounts prefer GitHub OIDC scoped deployment roles.

## Learner Lab S3 restriction recovery
If an existing project's initial apply failed with an explicit denial of GetBucketObjectLockConfiguration, update the storage module. Confirm the existing project bucket is accessible with HeadBucket and the expected account. Remove only the obsolete aws_s3_bucket state association, then create a fresh plan. The bucket is retained and adopted by terraform_data. Do not delete or recreate the AWS bucket.

```bash
terraform -chdir=terraform state rm module.storage.aws_s3_bucket.data
terraform -chdir=terraform plan -var="enable_compute=true" -out=deploy.tfplan
```

Review the refreshed plan, then apply it. On a fresh installation there is no obsolete state association and no state migration is necessary.
