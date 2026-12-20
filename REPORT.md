# CSS4005 Final Project Report

**WORKING DRAFT - full AWS deployment and measured cloud evidence pending.** Partial infrastructure was created in AWS Learner Lab, then removed at the student's request to stop additional credit use. Verified local application and CI results are included. Cloud drill results, the full demo and final submission remain incomplete.

## 0. Cover

| Field | Value |
|---|---|
| Student | Inria Kalalo (3388 is the variant prefix suffix; verify full student ID separately) |
| Course | CSS4005 Cloud Infrastructure Construction |
| Stream | Pending confirmation |
| Project | Conference Papers |
| Track | AWS Academy Learner Lab |
| Region | us-east-1 planned; two available AZs selected by Terraform |
| Repository | https://github.com/Inria-io/conference-papers-cloud |
| Demo video | Local demo possible; full cloud demo pending |
| Submission date | Pending |

## 1. Variant applied

| Field | My value | Implementation / planned evidence |
|---|---|---|
| theme | Conference Papers | .env.example, kubernetes/app.yaml, paper CRUD |
| resource_prefix | ci-kalalo-inriaaltje-3388 | Terraform names, Project tags |
| vpc_cidr | 10.101.0.0/16 | terraform/modules/network |
| traffic_pattern | steady | ASG CPU target 55%, scripts/load-test.py |
| rpo | 1 h | 30 min logical backup, hourly EBS snapshot |
| rto | 4 h | timed restore and DB promotion pending |
| monthly_budget_usd | 40 | Learner Lab spend counter; only short-lived deployment after authorization |
| db_engine | mysql | two self-hosted MySQL VMs, GTID |
| clickhouse_required | no | ClickHouse excluded from cloud deployment |
| cluster | managed-k8s-if-credits | K3s autoscaled VM fallback due credit/rules; ADR 1 |
| hpa_cpu_target | 60 | Kubernetes HPA |
| password_min_length | 15 | MySQL validate_password, app checker, tests |
| password_require_symbol | yes | MySQL MEDIUM policy, app checker, tests |
| alert_cpu_pct | 60 | EC2 ASG CPU alarm |
| alert_5xx_per_min | 20 | ALB target 5xx Sum alarm, 60 sec |
| backup_retention_days | 14 | S3 lifecycle, snapshot cleanup |

## 2. Architecture

### 2.1 Diagram

See docs/architecture.mmd. Users connect by HTTPS to an ALB across two public subnets. Layered private app and DB subnets isolate K3s nodes and MySQL primary/replica. A NAT gateway provides outbound-only egress. ECR stores immutable app images; S3 stores PDF attachments and logical backups; SSM stores encrypted parameters; CloudWatch receives metrics and logs.

### 2.2 Shared responsibility

AWS operates the physical cloud, hypervisor, managed S3, ECR, ALB, CloudWatch and Parameter Store services. I am responsible for Terraform, network rules, Linux patching, Kubernetes, MySQL installations, account permissions, app security, passwords, replication, backup schedules, retention, restores and monitoring. Self-hosting MySQL means no provider-managed database failover or patching.

### 2.3 Architecture Decision Records

See docs/adr.md for six ADRs: K3s fallback, single NAT, MySQL GTID, ALB TLS, identity and the Learner Lab S3 API restriction. Actual acceptance depends on verifying the Learner Lab constraints and capturing evidence.

## 3. Networking

| Tier | AZ | CIDR | Default route |
|---|---|---|---|
| Public | A | 10.101.1.0/24 | IGW |
| Public | B | 10.101.2.0/24 | IGW |
| App | A | 10.101.11.0/24 | NAT |
| App | B | 10.101.12.0/24 | NAT |
| DB | A | 10.101.21.0/24 | NAT |
| DB | B | 10.101.22.0/24 | NAT |

| Rule | Source | Port | Purpose |
|---|---|---|---|
| ALB | Internet | 80,443 | Redirect and HTTPS |
| App | ALB SG | 30080 | NodePort |
| App | App SG | TCP 6443,10250 | Kubernetes API and kubelet |
| App | App SG | UDP 8472 | Private Flannel VXLAN |
| DB | App SG | TCP 3306 | MySQL queries |
| DB | DB SG | TCP 3306 | MySQL replication |
| App/DB egress | Outbound destinations | All | Package repositories and AWS services |
| ALB egress | App SG | TCP 30080 | Backends |

A dedicated stateless DB NACL permits TCP 3306 from app/DB subnets, ephemeral return TCP and outbound traffic. The SG is a separate stateful control. No public SSH. Live DB reachability tests from internet and public tier are pending.

## 4. Compute, Linux and the Kubernetes cluster

Ubuntu 24.04 VMs use EC2 launch templates with encrypted root disk, IMDSv2, automatic security updates, SSM and no public IP. MySQL runs as a systemd service with its own user. K3s has a control-plane server and agents in an ASG across both zones. Deployment runs as UID 10001, with resource requests/limits, healthz/readyz probes, zone spreading, NodePort, ConfigMap, secret files and HPA CPU target 60%. At least two replicas are configured.

Kubernetes secret values are fetched from SSM at deploy time and copied to 0400 files by a non-root init container. K3s join token is read from the encrypted parameter.

The initial EC2 launch was rejected because security groups were specified at the instance level alongside a network interface. The launch templates were corrected to configure subnet, private IP and security groups on the primary interface. The corrected mock plan passed; the paid apply was stopped for budget reasons. Evidence pending: node list, zones, deployment status, HPA, rollout history, systemd, open ports, pod and node failure drills.

## 5. Load balancing and auto scaling

ALB uses HTTPS 443 and HTTP redirect on 80, backend NodePort 30080 and readiness target probe /readyz. HPA target 60%, 2–5 pods. ASG target average CPU 55%, minimum 2, maximum 4. Steady load test uses scripts/load-test.py to record request result and latency. The certificate is self-signed for lab purposes; browser trust warning must be documented.

Evidence pending: load graphs, target state, TLS inspection, pod replacement, worker termination, scaling out/in and request failures during rollover.

## 6. Storage

S3 bucket is account-scoped using the personal prefix, public access blocked, versioning and AES-256 encryption enabled. The initial Learner Lab apply created the bucket but failed on the provider’s prohibited Object Lock configuration read. The base bucket lifecycle is managed by a Terraform-triggered AWS CLI helper using permitted APIs; native Terraform resources configure security, versioning and retention. The existing bucket was confirmed accessible; successful recovery is pending. Attachment objects transition to STANDARD_IA after 30 days and noncurrent versions expire after 14 days. Logical backups expire after 14 days. The application's S3 download returns a 60-second signed URL. MySQL uses its own encrypted data EBS volume and hourly snapshots.

S3 was created under the project prefix. The AWS CLI confirmed the bucket was accessible, AES256 encryption was enabled and all four public access block flags were true. Terraform created versioning, lifecycle, encryption and public access block resources before the EC2 error. The student later authorized cleanup. Presigned access, expiry, DB data disks and snapshots remain untested.

## 7. Self-hosted database

MySQL primary 10.101.21.10 and replica 10.101.22.10, GTID asynchronous replication. Admin owns the campus schema, app_rw has only SELECT/INSERT/UPDATE/DELETE, app_ro only SELECT; replication has REPLICATION SLAVE. Bootstrap creates tables before app starts. MySQL validate_password MEDIUM, length 15, one special character. Logical backup runs every 30 minutes and snapshots every hour. Backup scripts retain 14 days. The replica can be promoted after the primary is fenced.

Local Docker MySQL 8.4.6 and the FastAPI app ran successfully. Readiness returned true for database and local storage. Live local CRUD, PDF upload/download SHA256 equality, and app password policy (minimum 15 characters with symbol) were verified; see docs/evidence/local-live.txt. Actual cloud MySQL version, replica status, grants, DB-level password rejection, restore and failover remain untested.

| Responsibility | Self-hosted MySQL | RDS MySQL |
|---|---|---|
| Backups | User scripts and snapshots | Managed backup configuration |
| Patching | User-managed OS and database | Managed infrastructure and DB maintenance |
| Failover | Manual promotion and endpoint cutover | Managed Multi-AZ option |
| Monitoring | Custom MySQL metrics and logs | Integrated service metrics |
| Cost/effort | VM and disk fees, more operator effort | Managed DB fees, lower operational effort |

Self-hosted is necessary here to demonstrate practical database operations. In production, a managed service can reduce operator workload if budget and requirements allow.

## 8. Identity and secrets

Learner Lab uses LabInstanceProfile. Example scoped app policy is docs/lab-role-policy.example.json; real credentials should be role-scoped by workload, with SSM, S3 and ECR access only as required. The lab role is broader, so record the difference. SSM SecureString contains app DB, operator/replication credentials, signing key and join token. Generated Terraform values are sensitive and state remains local, excluded from git. No actual credentials are placed in code. Rotation plan in docs/runbook.md.

Evidence pending: effective policy, IAM restrictions, secret access, file permissions, repo and image scan results.

## 9. Containers and CI/CD

Docker multi-stage non-root image uses FastAPI. ECR immutable SHA tags and scan-on-push. GitHub Actions verifies lint and tests, Terraform validate, gitleaks history, Trivy config and CRITICAL image gate before pushing. Deployment downloads an artifact and calls SSM Run Command, waits for readiness, rolls back if rollout fails. Deployment requires DEPLOY_ENABLED=true and short-lived lab credentials. The first expanded CI run failed during setup because the referenced Trivy tag lacked the required v prefix. The action was pinned to a verified release commit. The subsequent GitHub workflow completed successfully: lint, tests, Terraform validation and mock plan, Gitleaks, Trivy IaC scan, Docker image build and CRITICAL image gate all passed. Cloud deployment was deliberately skipped. See docs/evidence/ci-verification.txt.

## 10. Security checks — findings table

| Check | Tool / method | Finding or status | Severity / action |
|---|---|---|---|
| Secret scanning | Gitleaks history | CI completed successfully; local history scan found no leaks | Gate on findings |
| Image scan | Trivy and ECR | Docker build and Trivy CRITICAL gate passed in CI; ECR scan pending | Gate on critical |
| IaC scan | Trivy config | CI step completed; findings require review of logs | Document and fix/accept |
| Password | MySQL and app | Local checker rejected weak password and accepted compliant sample | Cloud DB enforcement test pending |
| Network | SG and DB NACL | No public DB/SSH in code | Live test pending |
| Storage | S3 access/encryption | Private, versioned, encrypted in code | Live test pending |
| IAM | LabRole / example policy | Broad shared role limitation | Document as lab restriction |
| TLS | ALB HTTPS | Self-signed certificate in lab design | Browser evidence pending |

## 11. Infrastructure as Code

Terraform modules: network, security, storage, database, cluster, monitoring. Terraform state will be protected on the student's local device and excluded from git. The lock file records signed provider versions. Variant values in terraform.tfvars.example and local terraform.tfvars. Terraform init and validate completed locally. The full architecture mock plan test passed (one test, no AWS resources). Docker Compose configuration parsing succeeded; ten local Python tests passed and Ruff lint/format checks passed. See docs/evidence/local-validation.txt for the test and validation output. Initial AWS apply created networking, SSM parameters, S3, ECR, monitoring configuration and DB launch templates, but was blocked before EC2 instances were launched. Post-fix live plan showed 20 to add, 2 to change and 0 to destroy. Full apply/reapply timing and cloud service verification remain pending.

## 12. Monitoring and logging

Terraform defines the CloudWatch dashboard, EC2 CPU >60, ALB target 5xx >20/min, unhealthy targets >0, replica lag >300 sec, primary disk >80% alarms. The application metrics collector publishes request rate, errors, mean latency, Pod restarts, HPA replicas and node CPU/RAM. Fluent Bit ships app container logs; CloudWatch agent ships MySQL logs. Logs Insights request-ID query is included. Alarm and recovery actions publish to a project SNS topic. A live deployment is needed for graphs, an alarm firing and resolving, and notification subscription verification.

## 13. High availability, Well-Architected and cost

Zone drill, database failover, backup restoration and measured RTO/RPO are pending. Authorized teardown completed: 67 resources destroyed, zero remaining Terraform state addresses, NAT gateway deleted, zero project VPCs, Elastic IP allocations and live EC2 instances. See docs/evidence/teardown.txt. The K3s server and NAT are single-zone components, so full independence from failure of their zone is a limitation. Testing a worker-zone failure is distinct from proving loss of any entire AWS zone.

**Operational excellence.** IaC, CI, runbook and metrics make operations repeatable; live drill results are pending.

**Security.** Tier SGs, NACL, encrypted S3/EBS, non-root app, SSM credentials and scans form defense in depth.

**Reliability.** Multi-zone app workers, health-checked ALB, replicas, backups and replication reduce failures; control-plane and NAT single points remain.

**Performance efficiency.** Small instances, resource requests, HPA and ASG fit steady traffic; measured capacity pending.

**Cost optimization.** One NAT, K3s fallback, short deployment windows, small instances, lifecycle transitions and teardown limit costs.

**Sustainability.** Right-sizing, scale-in and teardown avoid unnecessary idle resource consumption.

Preliminary public-rate estimate (us-east-1, 730 hours, before storage, logs, snapshots, data transfer and ALB LCU): five t3.small at about $0.0209/hr = $76.29; NAT at $0.045/hr = $32.85; ALB at $0.0225/hr = $16.43; three public IPv4 at $0.005/hr = $10.95. Approximate subtotal $136.52/month. EKS control plane alone is $73/month at $0.10/hr. The full always-on design exceeds the $40 cap, so lab deployment must be time-limited. AWS Pricing Calculator estimate and actual spend counter must be captured. A partial deployment created a NAT gateway and other project resources. The student requested no additional paid deployment and authorized teardown. All tracked project resources were removed; actual billing evidence must still be checked in the Learner Lab spend counter because its display may lag.

## 14. Reflection

The hardest design concern is combining the required multi-AZ workloads, limited Learner Lab permissions, DB replication and a small credit budget. The proposed fallback and short test windows keep the design feasible as a learning exercise. A future deployment should collect objective test timings, fix actual findings, then consider redundant control plane and egress. Actual implementation challenges included the lab Object Lock API restriction, Windows command quoting and EC2 network-interface conflicts. Those code issues were addressed and tested with Terraform validation, but full cloud apply was stopped to avoid further credit use. The student should add personal reflection after reviewing the code and demonstration.

### Sources and tools used

- Course assignment and report template provided by instructor.
- Original app template: https://github.com/weeebdev-edu/css4005-final-project
- AWS EKS pricing: https://aws.amazon.com/eks/pricing/
- EC2 T3 pricing: https://aws.amazon.com/ec2/instance-types/t3/
- VPC/NAT/IP pricing: https://aws.amazon.com/vpc/pricing/
- ALB pricing: https://aws.amazon.com/elasticloadbalancing/pricing/
- AWS SSM: https://docs.aws.amazon.com/systems-manager/latest/userguide/setup-instance-permissions.html
- Terraform AWS provider, Kubernetes/K3s, Docker, GitHub Actions, CloudWatch.
- OpenAI Codex assisted with scaffolding, implementation, review, documentation and validation. The student must review the source code and explain decisions during defense.
