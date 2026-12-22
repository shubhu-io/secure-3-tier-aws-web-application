# Secure 3-Tier AWS Web Application

> A three-tier AWS portfolio project for `ap-south-1` (Mumbai), provisioned with Terraform, packaged with Docker, and deployed with Jenkins.

[![AWS](https://img.shields.io/badge/AWS-ap--south--1-orange.svg?logo=amazonwebservices&logoColor=white)](https://aws.amazon.com)
[![Terraform](https://img.shields.io/badge/Terraform-%235835CC.svg?logo=terraform&logoColor=white)](https://www.terraform.io)
[![Docker](https://img.shields.io/badge/Docker-%232496ED.svg?logo=docker&logoColor=white)](https://www.docker.com)
[![Jenkins](https://img.shields.io/badge/Jenkins-%23D24939.svg?logo=jenkins&logoColor=white)](https://www.jenkins.io)
[![Node.js](https://img.shields.io/badge/Node.js-v22-green.svg?logo=nodedotjs&logoColor=white)](https://nodejs.org)
[![React](https://img.shields.io/badge/React-18-blue.svg?logo=react&logoColor=white)](https://react.dev)
[![MySQL](https://img.shields.io/badge/MySQL-8.0-blue.svg?logo=MySQL&logoColor=white)](https://www.MySQL.org)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](./LICENSE)

---

### 🚀 Quick Navigation

| 📖 Step-by-Step AWS Setup | 🖥️ Run Free Locally | 🗺️ Architecture Gallery |
|---|---|---|
| [**Implementation guide**](./docs/getting-started.md)<br>*(Local demo, AWS, Jenkins, and troubleshooting)* | [**Docker Compose quick start**](#-quick-start) | [**Architecture diagrams**](./diagrams/README.md) |

---

## 🏛️ Master Architecture Blueprint

The application uses a public ALB, private app subnets, and isolated database subnets across two Availability Zones in `ap-south-1`. The dev example uses one desired app instance and single-AZ RDS.

![Overall Architecture](diagrams/architecture.png)

[Open the detailed AWS architecture diagram](diagrams/architecture-detailed.svg) for subnet CIDRs, traffic ports, Jenkins, and monitoring.

### 3-Tier Architecture Highlights

1. **Presentation Tier (Public Web Subnets):**
   - **Route 53 + AWS WAF v2 (opt-in via `enable_waf`):** DDoS mitigation, SQLi & XSS inspection, and bad bot blocking.
   - **Application Load Balancer (ALB):** Public entry point across two Availability Zones that routes requests to private app targets. HTTPS is enabled when a domain is configured.
2. **Application Tier (Private App Subnets — Zero Public IPs):**
   - **Auto Scaling Group (ASG):** Elastic EC2 instances distributed across `ap-south-1a` and `ap-south-1b`.
   - **Containerized Stack:** Docker containers running React Frontend (Nginx reverse proxy on port 80) and Node.js Express REST API (port 3000).
   - **Outbound Connectivity:** NAT Gateway provides secure outbound internet access for package updates and container pulls.
3. **Database Tier (Private Isolated DB Subnets):**
   - **Amazon RDS MySQL 8.0:** Single-AZ in the dev example. The prod example enables Multi-AZ.
   - **Security:** Accessible exclusively from Application EC2 security groups on port 3306; strictly isolated from internet routes.

---

## 🧰 Technology Stack

| Layer | Technologies Used | Key Responsibilities |
|---|---|---|
| **Presentation** | React 18, Vite, Nginx | Responsive SPA, static asset caching, API proxying |
| **Application** | Node.js 22 LTS, Express.js | REST API, JWT authentication, bcrypt password hashing |
| **Database** | MySQL 8.0 on Amazon RDS | Relational storage, automated backups, encryption at rest |
| **Infrastructure** | Terraform v1.9+, AWS Cloud (`ap-south-1`) | Declarative IaC, S3 remote state, DynamoDB state locking |
| **CI/CD Automation** | Jenkins | Application tests, image builds, Trivy scans, and EC2 instance refresh |
| **Containerization** | Docker, Amazon ECR | Multi-stage slim container builds, immutable SHA image tagging |
| **Security & IAM** | AWS WAF (opt-in), KMS, SSM Parameter Store | Dynamic secret injection, IMDSv2 enforcement, zero open SSH (Port 22) |
| **Observability** | CloudWatch Metrics, Alarms, SNS | Automated health checking, CPU tracking, email incident notifications |

---

## ⚡ Quick Start

### 1. Run Locally (Free — No AWS Account Needed)

This app has 3 parts that Docker starts together: **Frontend** (React + Nginx), **Backend** (Node.js + Express API), and **Database** (MySQL).

**Windows (easiest — 2 clicks):**
1. Install and open **Docker Desktop**. Wait until it shows **"Engine running"**.
2. In the project folder, double-click [Start-Demo.cmd](./Start-Demo.cmd).
   - The first start takes 2–5 minutes to build the containers.
   - Your browser opens automatically at [http://localhost:8080](http://localhost:8080) once MySQL is ready.
3. **Test it:** Sign up with a demo email and password, log in, add an item, and delete it.
4. **Stop it:** Double-click [Stop-Demo.cmd](./Stop-Demo.cmd). Your saved items are kept for next time.

**Terminal (any OS, with Docker running):**

```bash
docker compose -f docker/docker-compose.yml up -d --build
```

* **Web UI:** [http://localhost](http://localhost)
* **Database readiness:** [http://localhost/health/ready](http://localhost/health/ready)
* **Stop local containers:** `docker compose -f docker/docker-compose.yml down`

---

### 2. Deploy to AWS (`ap-south-1` Mumbai — Optional, Can Cost Money)

Only do this after the local run works. AWS resources (ALB, NAT Gateway, EC2, RDS) incur charges while running.

1. **Install & log in:** Install **AWS CLI**, **Terraform** (1.5+), and **Git Bash**, then run:
   ```bash
   aws configure
   aws sts get-caller-identity
   terraform version
   ```
2. **Create Terraform state storage (one time only):**
   ```bash
   bash terraform/scripts/bootstrap-state.sh ap-south-1 YOUR_UNIQUE_STATE_BUCKET
   cp terraform/environments/dev/terraform.tfvars.example terraform/environments/dev/terraform.tfvars
   ```
   - Edit `terraform/environments/dev/backend.hcl` and replace `your-org-terraform-state` with your bucket name.
   - Edit `terraform/environments/dev/terraform.tfvars` and set a short unique `project_name` and `notification_email`.
3. **Create the AWS infrastructure:**
   ```bash
   terraform -chdir=terraform init -backend-config=environments/dev/backend.hcl
   terraform -chdir=terraform validate
   terraform -chdir=terraform plan -var-file=environments/dev/terraform.tfvars -out=dev.tfplan
   terraform -chdir=terraform apply dev.tfplan
   terraform -chdir=terraform output -raw app_url
   ```
4. **Deploy the app with Jenkins:**
   - Create a **Pipeline script from SCM** job on a `docker` + `linux` agent pointing to this repo and script path `cicd/Jenkinsfile`.
   - Click **Build with Parameters**: `CLOUD=aws`, `ENVIRONMENT=dev`, `REGION=ap-south-1`, `PROJECT=<your project_name>`, `AUTO_DEPLOY=true`, `DEPLOY_K8S=false`, `ALB_URL=<your app_url>`.
   - Wait for the Auto Scaling group instance refresh to finish, then open `app_url` and test login + adding an item.
5. **Delete everything when done (stops billing):**
   ```bash
   terraform -chdir=terraform destroy -var-file=environments/dev/terraform.tfvars
   ```

For troubleshooting tables and full details, see the [implementation guide](./docs/getting-started.md).

---

## 📸 Live Deployment Verification

Live captures validating the platform active in **AWS Region `ap-south-1` (Mumbai)**:

### 1. Web Application Ingress & UI Authentication
![Application UI Login](screenshots/deployment/01-app-ui-login.png)

### 2. ALB `/health` & Database Connectivity Probe
![ALB /health & API Endpoint Verification](screenshots/deployment/02-app-health-json.png)

*For more verification details and console checklists, see [`screenshots/README.md`](./screenshots/README.md).*

---

## 📚 In-Depth Documentation Hub

Detailed operational runbooks, architectural deep dives, and disaster recovery strategies are modularized into dedicated guides:

| Technical Area | Guide Link | Focus |
|---|---|---|
| **Step-by-Step Implementation** | [Getting started](./docs/getting-started.md) | Local demo, Terraform, Jenkins, and troubleshooting |
| **Architecture Blueprints** | [`diagrams/README.md`](./diagrams/README.md) | 10 high-resolution Full HD architecture diagrams & explanations |
| **VPC & Networking** | [`docs/architecture/network.md`](./docs/architecture/network.md) | Subnet CIDRs, NAT gateways, route tables & security groups |
| **Security Architecture** | [`docs/architecture/security.md`](./docs/architecture/security.md) | 5-layer Defence-in-Depth model & CIS AWS Benchmark alignment |
| **CI/CD Pipelines** | [`docs/architecture/cicd.md`](./docs/architecture/cicd.md) | Jenkins automation pipeline with Trivy security gates |
| **Disaster Recovery** | [`docs/architecture/disaster-recovery.md`](./docs/architecture/disaster-recovery.md) | Multi-AZ failover, PITR backups, RTO < 60s & RPO = 0s |
| **Auto-Recovery Lifecycle** | [`docs/architecture/overview.md`](./docs/architecture/overview.md) | Self-healing timeline for EC2 instance termination |
| **Kubernetes Architecture** | [`diagrams/README.md#8-kubernetes-aws-eks-architecture`](./diagrams/README.md) | AWS EKS cluster, worker nodes, pod autoscaling & ALB Ingress blueprint |
| **Monitoring & Alarms** | [`docs/operations/monitoring.md`](./docs/operations/monitoring.md) | CloudWatch metrics, alarms inventory & SNS alert routing |
| **Troubleshooting Guide** | [`docs/operations/troubleshooting.md`](./docs/operations/troubleshooting.md) | Step-by-step resolution for deployment, host, or database faults |
| **Cost & Budget Guide** | [`docs/cost-guide.md`](./docs/cost-guide.md) | AWS pricing calculator, free tier maximization & cleanup steps |

---

## 🧹 Cleanup & Teardown

To avoid ongoing AWS charges after evaluation, destroy all provisioned infrastructure:

```bash
cd terraform
terraform destroy -var-file="environments/dev/terraform.tfvars"
```

---

## 📄 License & Contributing

* **License:** Distributed under the [MIT License](./LICENSE).
* **Contributing:** Pull requests and improvements are welcome! Please read [CONTRIBUTING.md](./CONTRIBUTING.md).

