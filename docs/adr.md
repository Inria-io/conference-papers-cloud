# Architecture Decision Records

## ADR 1 — AWS Learner Lab and K3s fallback
**Context.** The personal variant requests managed Kubernetes if credits allow. The Learner Lab has a limited credit balance and restricted IAM. The assignment expressly permits the autoscaled K3s fallback.
**Decision.** Use a private K3s server and an ASG of at least two workers in two zones, HPA target 60%. Verify the lab restrictions and spend evidence before defense.
**Alternatives.** EKS, or fixed-node K3s. EKS has a recurring control-plane charge. Fixed nodes are a different variant and lack node scaling.
**Consequences.** Lower short-lived experiment cost, but the single server is a failure domain and Kubernetes control-plane operations are our responsibility. A true control-plane HA deployment would need additional failure domains and resources. The worker/zone drill must explicitly identify this limitation.

## ADR 2 — Single NAT gateway
**Context.** Private app and DB subnets need outbound access to OS repositories, SSM, ECR and AWS APIs.
**Decision.** One zonal NAT Gateway in public subnet A. Two private route tables route through it.
**Alternatives.** NAT per zone; private endpoints.
**Consequences.** Lower recurring cost. If NAT zone A fails, surviving private nodes may lose fresh external connections; existing local workloads can still communicate inside the VPC. A production system with full zone independence would use redundant egress.

## ADR 3 — MySQL on EC2 with GTID replication
**Context.** The assignment requires a self-hosted MySQL primary and replica in distinct zones; RPO is 60 minutes, RTO 4 hours.
**Decision.** GTID asynchronous replication; separate encrypted gp3 data disks, logical dumps every 30 minutes and hourly snapshots. Manual promotion after fencing the primary.
**Alternatives.** Synchronous Group Replication or RDS Multi-AZ. Both have extra requirements; RDS is prohibited by the assignment.
**Consequences.** We manage patching, schema, users, restore and failover. Replication may lose recent transactions. Measure actual lag and data loss.

## ADR 4 — Internal NodePort and TLS at ALB
**Context.** The app must use HTTPS and be reachable from outside the VPC while private workloads have no public IP.
**Decision.** ALB listens on 443 and redirects 80 to HTTPS; ALB target group forwards to worker NodePort 30080. Self-signed certificate imported into ACM for lab-only HTTPS.
**Alternatives.** Public domain and ACM-issued certificate; full ingress controller; direct public node ports.
**Consequences.** Self-signed cert causes a browser trust warning. The ALB is the only public entry point. Production should use a publicly trusted certificate and secure backend transport if necessary.

## ADR 5 — Temporary identity and secret management
**Context.** Learner Lab restricts creating IAM roles. Temporary credentials expire after each session.
**Decision.** Reuse LabInstanceProfile; store app and DB secrets in SSM SecureString, fetch them using instance credentials, create Kubernetes Secret at deploy time; use GitHub's encrypted temporary credential secrets if a CI rollout is authorized.
**Alternatives.** Dedicated scoped instance roles, OIDC, workload identity, or long-lived credentials.
**Consequences.** LabRole has broader permissions than our intended app role; document the gap and example least-privilege JSON. Rotate/refresh temporary CI secrets each session. Protect Terraform state as it contains sensitive generated values.

## ADR 6 � S3 Object Lock API restriction in Learner Lab
**Context.** The lab service control policy explicitly denies s3:GetBucketObjectLockConfiguration. The AWS provider calls this API during refresh of a general-purpose S3 bucket even though Object Lock is not requested. The initial apply created the bucket but stopped on this read.
**Decision.** Manage the base bucket lifecycle using Terraform's terraform_data and a small idempotent Python AWS CLI helper. It uses HeadBucket with an expected account, CreateBucket only if absent, project tags, and version-aware deletion. Keep versioning, lifecycle, encryption and all four public access blocks as native Terraform AWS resources. Adopt the already-created project bucket via the helper after removing only the obsolete state mapping.
**Consequences.** The project does not require Object Lock, and never calls that prohibited API. The helper tracks the bucket lifecycle but offers less granular drift detection than a native bucket resource. The exact existing bucket's ownership must be confirmed before migration. Do not weaken lab permissions or delete a different project bucket.
