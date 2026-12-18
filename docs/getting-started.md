# Run and deploy the AWS three-tier app

Start with Docker Compose and complete a browser test. Then provision AWS, deploy with Jenkins, and repeat the same test through the load balancer. Run shell commands in Bash from the repository root unless noted. On Windows, use Git Bash and start Docker Desktop before Step 1.

## 1. Run the app locally

### Windows with two clicks

1. Open **Docker Desktop** and wait until its engine says it is running.
2. In the project folder, double-click [Start-Demo.cmd](../Start-Demo.cmd). Wait for the browser to open at [http://localhost:8080](http://localhost:8080).

In the browser, make a demo account, log in, and add your first item. Double-click [Stop-Demo.cmd](../Stop-Demo.cmd) when you're done. Your saved items will be there the next time you start. If the window shows an error, it tells you what to check before you try again.

### Terminal setup and troubleshooting

If you launched the Windows demo, use `http://localhost:8080` in the checks below. The terminal setup uses `http://localhost` by default.

```bash
docker info
docker compose -f docker/docker-compose.yml up -d --build
docker compose -f docker/docker-compose.yml ps
```

Open [http://localhost](http://localhost). Register with a demo email and a password you use only for the demo, sign in, then create, list, and delete an item. Open [http://localhost/health/ready](http://localhost/health/ready) to check that the API can reach MySQL. With `curl` installed, run the same flow from the terminal.

```bash
curl -f http://localhost/health/ready
bash tests/application/integration.sh http://localhost
```

| Symptom | How to fix it |
| --- | --- |
| `Cannot connect to the Docker daemon` | Start Docker Desktop or the Docker service and check `docker info` before retrying. |
| `Port is already allocated` | Stop the process using that port or override the matching `FRONTEND_PORT_MAP`, `BACKEND_PORT_MAP`, or `DB_PORT_MAP`. For example, run the Compose command with `FRONTEND_PORT_MAP=8080` and use `http://localhost:8080`. |
| Page loads but login returns `404` | Rebuild the frontend with `docker compose -f docker/docker-compose.yml up -d --build frontend`. In [nginx.conf](../docker/nginx/nginx.conf), the `/api/` location uses `proxy_pass $backend;` to preserve the full API path. |
| `/health/ready` returns `503` | Run `docker compose -f docker/docker-compose.yml logs --tail=50 db backend`. Check that MySQL is healthy and the configured credentials still match the existing local database volume. |

## 2. Provision the AWS dev environment

Install Terraform 1.5+ and AWS CLI, and sign in to the AWS account you intend to use. ALB, NAT Gateway, EC2, and RDS can generate charges. Confirm the account and plan before applying.

```bash
aws sts get-caller-identity
terraform version
```

For a new environment, create the state bucket and lock table once. Replace `YOUR_UNIQUE_STATE_BUCKET` with a globally unique S3 bucket name.

```bash
bash terraform/scripts/bootstrap-state.sh ap-south-1 YOUR_UNIQUE_STATE_BUCKET
cp terraform/environments/dev/terraform.tfvars.example terraform/environments/dev/terraform.tfvars
```

Set the bucket name in `terraform/environments/dev/backend.hcl`. In `terraform.tfvars`, choose a short, unique `project_name` to avoid S3 bucket-name collisions. Keep `environment = "dev"` and use that same project name in Jenkins. For a self-hosted Jenkins controller, also set `aws_enable_jenkins = true` and set `aws_jenkins_ingress_cidrs` to your public IP with `/32`. Leave `domain_name` empty for the first HTTP demo and use demo credentials.

```bash
terraform -chdir=terraform init -backend-config=environments/dev/backend.hcl
terraform -chdir=terraform validate
terraform -chdir=terraform plan -var-file=environments/dev/terraform.tfvars -out=dev.tfplan
terraform -chdir=terraform apply dev.tfplan
terraform -chdir=terraform output -raw app_url
```

The plan should show a public ALB, private app subnets, isolated database subnets, ECR, an Auto Scaling group, and RDS. Terraform provisions the resources. The first application release still needs the two Docker images in ECR.

| Symptom | How to fix it |
| --- | --- |
| `terraform` or `aws` is missing | Install the missing CLI, reopen the shell, and rerun the version or identity check. |
| `ExpiredToken` or the wrong AWS account | Refresh the credentials for the intended profile and rerun `aws sts get-caller-identity`. |
| `NoSuchBucket` or a missing lock table | Check the bucket name and region in `backend.hcl`. The bootstrap script creates the named S3 bucket and `terraform-locks` in `ap-south-1`. Rerun `init` after correcting the settings. |
| `BucketAlreadyExists` while creating the CloudTrail bucket | For a fresh deployment, choose another short `project_name` in the dev variables and regenerate the plan. |

## 3. Release from Jenkins

1. Use a Jenkins agent with labels `docker` and `linux`. In that agent, confirm `docker info`, `jq --version`, and `aws sts get-caller-identity`. The AWS identity needs permission to push images to ECR, update the app's SSM image references, and start an ASG instance refresh. The optional Terraform Jenkins controller has a deployment role attached.
2. Create a **Pipeline script from SCM** job pointing to your repository and branch. Set the script path to `cicd/Jenkinsfile`. Install **Workspace Cleanup** if Jenkins cannot resolve `cleanWs`.
3. Run **Build with Parameters**. Set `CLOUD=aws`, `ENVIRONMENT=dev`, `REGION=ap-south-1`, and `PROJECT` to the value in your dev variables. Enable `AUTO_DEPLOY`, leave `DEPLOY_K8S` disabled, and paste `app_url` into `ALB_URL`. Leave `IMAGE_TAG` blank to use the Git SHA.
4. Confirm Jenkins pushed both images and printed `Instance refresh started`. Check the Auto Scaling group in AWS until the refresh reports **Successful**. Use the ALB URL to repeat the browser test from Step 1.

```bash
ALB_URL=$(terraform -chdir=terraform output -raw app_url)
curl -f "$ALB_URL/health/ready"
bash tests/application/integration.sh "$ALB_URL"
```

| Symptom | How to fix it |
| --- | --- |
| Build is stuck in the Jenkins queue | Check for an online agent with both `docker` and `linux` labels and an available executor. |
| ECR push or SSM update gets `AccessDenied` | Check the AWS identity inside the Jenkins agent. Verify its deployment policy allows the logged action for the matching project, region, and environment. |
| Trivy fails on a high or critical finding | Open the scan report, update the affected dependency or base image to a fixed version, then rebuild and rerun the pipeline. |
| First ALB request returns `502` or `503` | Confirm the release pushed both ECR images and updated both SSM image references. Wait for the refresh, then check ALB target health. On an unhealthy instance use Systems Manager Session Manager and inspect `sudo tail -n 80 /var/log/user-data.log` or `sudo docker compose -f /opt/app/docker-compose.yml logs --tail=50`. |
| `/health` passes but `/health/ready` or login fails | Check the backend logs, the RDS instance status, and the DB security group's inbound TCP `3306` rule from the app security group. Then run the application integration test through the ALB. |

For controller setup details, see the [Jenkins guide](deployment/jenkins.md).

## 4. Shut down the demo

On Windows, double-click [Stop-Demo.cmd](../Stop-Demo.cmd). For the terminal setup, run the command below. Compose keeps the local database volume by default.

```bash
docker compose -f docker/docker-compose.yml down
```

When you are ready to remove the AWS dev environment, review the destroy plan before confirming. Review retention needs for any data you created. The dev profile skips the final RDS snapshot and the bootstrapped state backend is managed separately.

```bash
terraform -chdir=terraform plan -destroy -var-file=environments/dev/terraform.tfvars
terraform -chdir=terraform destroy -var-file=environments/dev/terraform.tfvars
```

If ECR repositories are non-empty, Terraform may report `RepositoryNotEmpty`. Confirm the environment and remove its demo images only when you no longer need them, then retry. Check AWS after cleanup for any resources retained by your account or Terraform settings.
