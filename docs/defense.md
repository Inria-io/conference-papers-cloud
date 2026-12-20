# Seven-minute presentation and oral defense guide

This outline is provisional until the cloud demonstration is complete. Local application tests and the CI workflow are verified; AWS deployment was partial and was cleaned up at the student�s request.

| Time | Slide / activity | Key point |
|---|---|---|
| 0:00–0:45 | Conference Papers | Problem, self-hosted MySQL, 2 private zones, personal variant |
| 0:45–2:00 | Architecture diagram | ALB, public/app/DB subnets, egress, S3, ECR, SSM, CloudWatch |
| 2:00–3:00 | Terraform & Kubernetes | Modules, K3s fallback, probes, 2 pods, HPA 60% |
| 3:00–4:00 | Database & security | GTID, 15-char password, DML vs read-only, backup 30 min |
| 4:00–5:00 | CI and monitoring | Immutable tags, scan gates, deploy via SSM, rollback, alarms |
| 5:00–6:30 | Measured drill | Insert verified live drill results and show evidence |
| 6:30–7:00 | Cost & lessons | $40 cap, actual spend, limits, teardown evidence |

## Practice questions

- Why are app and DB VMs private? Explain routing, ALB SG reference, private subnet and NAT.
- Why use MySQL rather than RDS? Assignment requirements and operational responsibility.
- What happens if primary fails? Fence it, confirm replica caught up, promote, reconfigure application, measure loss and recovery.
- What are RPO and RTO? Maximum acceptable data loss and recovery duration, respectively; derive the schedule and drill targets from the variant.
- What happens if the control-plane zone fails? Existing pods may continue, but scheduling and egress can fail; explain the single-server/NAT limitation.
- What does a readiness probe do? Removes unready endpoints from serving; ALB checks the same path.
- What does HPA control versus ASG? Pod replicas versus EC2 worker capacity.
- Why enforce DML-only SQL permissions? Minimize damage if app credentials leak.
- How are secrets protected? SSM encryption, role-based retrieval, mounted files, ignored state/.env, expiration of lab credentials.
- Why are signed S3 URLs time-limited? They permit narrowly scoped temporary access to private objects.
- How can CI roll back? Immutable tag and previous Deployment revision.
- How do alerts differ from dashboard graphs? Metrics are time series, alarm checks thresholds and states.
- What prevents a surprise bill? Limited lab session, credit check, single NAT, teardown, cleanup of snapshots, no managed cluster recurring fee.
- What evidence proves actual deployment? Live endpoints, AWS resources, kubectl output, logs, drill measurements and actual billing snapshots.

## Local demonstration sequence (practice video)

1. Open http://localhost:8000/info and /readyz to show the theme, MySQL and successful readiness checks.
2. Open http://localhost:8000/docs and GET /api/items. Explain title and abstract as conference-paper metadata.
3. Open the synthetic demo record and demonstrate its attached sample-paper.pdf, then show the returned file.
4. Run POST /api/admin/check-password with a synthetic weak password and a compliant sample. Explain the 15-character and symbol rules.
5. Show the successful GitHub Actions run and its passed checks: https://github.com/Inria-io/conference-papers-cloud/actions/runs/50605469602
6. Show the architecture diagram and explain the partial AWS deployment and lab restriction recovery. Clearly identify all unexecuted cloud drills.

This sequence is a local practice demo and does not replace the required live cloud demonstration or its recorded failure/alert evidence.
