# Conference Papers Cloud

CSS4005 Cloud Infrastructure Construction — individual final project by Inria Kalalo.

Conference Papers extends the instructor's FastAPI campus-app template with a MySQL-backed paper catalogue and file attachments. The project uses Terraform, AWS Academy Learner Lab, self-hosted MySQL replication, K3s, Docker, S3, ECR, CloudWatch and GitHub Actions.

## Architecture

```mermaid
flowchart TB
    User -->|HTTPS| ALB[Application Load Balancer]
    subgraph AWS["VPC 10.101.0.0/16, two AZs"]
      AZ1["AZ A: app private subnet, K3s server/worker"]
      AZ2["AZ B: app private subnet, K3s worker"]
      DB1["AZ A: private MySQL primary"]
      DB2["AZ B: private MySQL replica"]
      ALB --> AZ1
      ALB --> AZ2
      AZ1 --> DB1
      AZ2 --> DB1
      DB1 -->|GTID replication| DB2
    end
    AZ1 --> S3[Private S3]
    AZ2 --> S3
    DB1 --> S3
    SSM[SSM SecureString] --> AZ1
    SSM --> DB1
    ECR[ECR] --> AZ1
    ECR --> AZ2
    GitHub[GitHub Actions] --> ECR
    GitHub -->|SSM deployment| AZ1
    AWS --> CW[CloudWatch]
```

The K3s control-plane server is a single point of failure; worker nodes and application replicas span two zones. See [decisions](docs/adr.md) and [runbook](docs/runbook.md). Deployment evidence and measurements are recorded in [REPORT.md](REPORT.md).

## Local development

Requires Docker Desktop and Git Bash (Windows) or bash (Linux/macOS).

```bash
cp .env.example .env
# Edit .env: generate a unique SECRET_KEY (32+ characters) and passwords.
docker compose up --build
curl http://localhost:8000/readyz
curl http://localhost:8000/info
```

Open [Swagger UI](http://localhost:8000/docs) for CRUD and attachment operations. Create a paper using POST /api/items with its title and abstract in description. Use the attachment endpoint to upload a PDF.

## Build the cloud environment

1. Start a Learner Lab session and configure its temporary AWS CLI credentials locally.
2. Check remaining credit and identify pre-existing lab resources independently of this project.
3. From the repository root, copy `terraform/terraform.tfvars.example` to `terraform/terraform.tfvars`. Keep actual passwords and state outside version control.
4. Run Terraform init, validate and plan. The default enable_compute=false avoids provisioning hourly compute, the NAT gateway and ALB. Other resources can still incur charges.
5. With sufficient credit, apply with enable_compute=true. Record the plan, start time, actual spend and results.
6. Build and scan the app image. Push an immutable image tag to ECR. Upload the deployment bundle and call the private K3s server via SSM.
7. Verify readiness and collect all evidence in the project report.

```bash
terraform -chdir=terraform init
terraform -chdir=terraform fmt -check -recursive
terraform -chdir=terraform validate
terraform -chdir=terraform plan -var enable_compute=true
terraform -chdir=terraform apply -var enable_compute=true
```

See [step-by-step deployment, tests, rollback, and teardown](docs/runbook.md).

## Repository layout

- `app/` — instructor FastAPI application with variant configuration and S3 signed download support.
- `terraform/` — network, security, storage, database, cluster, monitoring modules.
- `kubernetes/` — application, service, HPA, PDB and logging manifests.
- `scripts/` — deployment, metric collection and steady traffic testing.
- `.github/workflows/` — lint, tests, IaC/secret/image scans, immutable build and cloud rollout.
- `docs/` — architecture, ADRs, runbook and example least-privilege policy.

## Development verification

```bash
python -m pip install -r requirements-dev.txt
ruff check app tests
ruff format --check app tests
pytest -q
docker compose config --quiet
terraform -chdir=terraform test -var-file=terraform.tfvars.example
```

Original template: https://github.com/weeebdev-edu/css4005-final-project
