# Self-hosted Jenkins on EC2

Use this guide if you need a Jenkins controller for the [AWS demo](../getting-started.md). The controller adds an EC2 instance and storage to the dev environment.

## What you get

| Piece | What it is |
| ----- | ---------- |
| `terraform/cloud/aws/modules/jenkins/` | EC2 controller, security group, and deployment IAM role |
| `cicd/Jenkinsfile` | **Deploy** pipeline for tests, image builds, Trivy, ECR, SSM, and EC2 instance refresh |
| `cicd/Jenkinsfile-ci` | Separate CI job that expects tfsec and Checkov configuration files |
| `stack.json` | The manifest both pipelines read — one entry per service, zero pipeline edits |

The controller runs a **container** (Jenkins LTS + AWS CLI v2 + kubectl + Docker
CLI) on an EC2 instance. Its built-in node is the `docker && linux` agent; the
pipeline reaches AWS through the instance role via IMDSv2 — **no long-lived
keys are needed on the box**.

## 1. Provision the controller

In your environment file (e.g. `terraform/environments/dev/terraform.tfvars`):

```hcl
aws_enable_jenkins        = true
aws_jenkins_ingress_cidrs = ["203.0.113.5/32"] # Replace with your public IP.
```

Then apply:

```bash
cd terraform
terraform init -backend-config="environments/dev/backend.hcl"
terraform plan -var-file="environments/dev/terraform.tfvars" -out=plan.tfplan
terraform apply plan.tfplan
```

In the EC2 console, find the running instance named `<project>-dev-jenkins`. Use its instance ID for Session Manager and its public IPv4 address for the setup page on port `8080`.

## 2. Initial setup (first boot)

The user-data script builds the controller image and starts it on first boot
(`/var/log/jenkins-init.log` records the one-time admin password):

```bash
aws ssm start-session --target <INSTANCE_ID> --region <region>
sudo tail -f /var/log/jenkins-init.log      # or: cat /var/log/jenkins-init.log
```

Then, in the browser:

1. Open `http://<PUBLIC_IP>:8080`, paste the **initial admin password** from the
   log, and install the suggested plugins plus **Workspace Cleanup** for `cleanWs`.
2. **Manage Jenkins → Nodes → built-in node**: add the labels **`docker`** and
   **`linux`** (and raise executors to 2). The pipelines target
   `agent { label 'docker && linux' }`.
3. **Optional** — credentials:
   - **Manage Jenkins → Credentials → Global**, add two **Secret text**
     credentials: `aws-access-key-id` and `aws-secret-access-key`.
   - If you **skip** them, the pipeline automatically uses the controller's AWS
     **instance role** (the Jenkins module attaches the CI/CD policy) — keys are
     never stored anywhere.

## 3. Create the pipeline jobs

Both pipelines are **Pipeline script from SCM** pointing at this repo:

| Job | Script Path | Branch | Purpose |
| --- | ----------- | ------ | ------- |
| `secure-ntier-ci` | `cicd/Jenkinsfile-ci` | `*/develop`, PR builds | Gate changes: validate `stack.json`, CI every service, Terraform fmt/validate |
| `secure-ntier-deploy` | `cicd/Jenkinsfile` | `*/main` | Ship: CI → ECR push → SSM pointer → ASG refresh → (optional EKS) → smoke test |

Job config (both):

1. **New Item → Pipeline**
2. **Pipeline → Definition: Pipeline script from SCM**
   - SCM: `Git`, Repository URL: your repo, Branch Specifier per table above
   - Script Path: `cicd/Jenkinsfile` or `cicd/Jenkinsfile-ci`
3. **Build Triggers** (deploy job):
   - **GitHub hook trigger for GITScm polling** → GitHub webhook at
     `https://<JENKINS>/github-webhook/`, or Poll SCM (`H/5 * * * *`), or manual
     (the pipeline is parameterized).
4. Save.

### Deploy job parameters

| Parameter | Default | Meaning |
| --------- | ------- | ------- |
| `ENVIRONMENT` | `dev` | `dev` / `prod` — ECR/SSM/ASG naming |
| `REGION` | `ap-south-1` | AWS region |
| `PROJECT` | `secure-ntier` | name prefix |
| `AUTO_DEPLOY` | `true` | `false` = build + scan only (no push/deploy) |
| `IMAGE_TAG` | *(empty)* | override; empty = git SHA |
| `ALB_URL` | *(empty)* | smoke test target after deploy |
| `DEPLOY_K8S` | `false` | Keep disabled for the EC2 demo |

## 4. GitHub → Jenkins webhook (optional)

1. GitHub repo → **Settings → Webhooks → Add webhook**
2. Payload URL: `https://<JENKINS>/github-webhook/`
3. Content type `application/json`, events: **Just the push event**.
4. Enable **GitHub hook trigger for GITScm polling** on the job.

## 5. How both pipelines stay in sync

`stack.json` is the single source of truth for the tech stack. Every stage loops
over the manifest:

```text
stack-validate.sh   validate the manifest (names, ports, dockerfiles exist, 1 public service)
stack-ci.sh         for each service: ci_steps in toolchain → docker build → trivy scan
stack-push.sh       for each service: build + push to ECR (tags :sha + :latest)
deploy-ec2.sh       for each service: update SSM image pointer → ASG instance refresh
deploy-eks.sh       render k8s manifests per service → apply → roll → smoke test
```

Adding a service = one `stack.json` entry. No Jenkins or Jenkinsfile
edits.

## Manual run (no Jenkins needed)

The same scripts the pipelines call run by hand:

```bash
bash cicd/scripts/stack-validate.sh
bash cicd/scripts/stack-ci.sh                      # local build + scan
bash cicd/scripts/ecr-login.sh ap-south-1
bash cicd/scripts/stack-push.sh <git-sha> ap-south-1 secure-ntier dev
bash cicd/scripts/deploy-ec2.sh <git-sha> ap-south-1 dev secure-ntier
ALB_URL="http://..." ATTEMPTS=36 bash cicd/scripts/smoke-test.sh
```

## Troubleshooting

| Symptom | Cause / fix |
| ------- | ----------- |
| Can't open `:8080` | SG ingress; check `jenkins_ingress_cidrs` |
| `docker: command not found` | the agent node needs labels `docker` + `linux` |
| `Credentials 'aws-access-key-id' not found` | expected — pipeline falls back to the instance role; or create the credential |
| Pipeline can't auth to AWS | instance role missing the CI/CD policy — it is attached by the module; re-apply |
| Trivy can't find the image | the `-v /var/run/docker.sock` mount is missing on the agent |
| Smoke test times out | check `describe-instance-refreshes`; new images may not have caught up |

## Cleanup

```bash
# remove the controller (cost stops immediately)
cd terraform
terraform apply -var-file="environments/dev/terraform.tfvars"   # after aws_enable_jenkins = false
# or destroy everything
terraform destroy -var-file="environments/dev/terraform.tfvars"
```
