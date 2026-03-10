# AWS WordPress Terraform Template (Low-Cost, Production-Aware)

This repository deploys a cost-conscious WordPress stack on AWS using Terraform:
- Internet-facing ALB across two public subnets
- EC2 Auto Scaling Group in private subnets (Session Manager access, no SSH)
- Single-AZ RDS MySQL in private subnets
- One NAT Gateway for private subnet outbound access
- HTTPS listener support on the ALB (certificate placeholder)
- Basic CloudWatch alarms for EC2 CPU and ALB unhealthy hosts

This template uses placeholders only. Do not commit real credentials, domains, ARNs, or secrets.

## Architecture Diagram

```mermaid
graph TD
    User[Internet]

    AWS
        VPC
            Public Subnet A 
                ALB[ALB]
            end

            Public Subnet B
                NAT Gateway
            end

            Private Subnet A
                EC2A
            end

            Private Subnet B
                EC2B
                RDS MySQL
            end

            ASG[Auto Scaling Group]
        end
    end

    User --> ALB
    ALB --> ASG
    ASG --> EC2A
    ASG --> EC2B
    EC2A --> RDS
    EC2B --> RDS
    EC2A --> NAT
    EC2B --> NAT
```

## Networking Explanation

- ALB is deployed in public subnets and accepts internet traffic on `80` and `443`.
- EC2 instances run in private subnets to avoid direct internet exposure.
- A single NAT Gateway (in one public subnet) provides outbound internet for private instances so they can:
  - install packages during bootstrap
  - download WordPress
  - reach AWS Systems Manager (Session Manager)
  - reach AWS APIs and package repositories
- Single NAT is intentionally chosen to reduce cost; full HA would use one NAT per AZ.

## Secrets Handling Reality

- DB password is pulled from SSM Parameter Store (`SecureString`) via `db_password_ssm_parameter`.
- Secrets are kept out of Git and out of `terraform.tfvars.example`.
- Terraform state may still contain sensitive values depending on how resources and data sources are evaluated.
- Production environments should use stricter controls: secured remote state (S3 + KMS + DynamoDB lock), strict IAM boundaries, and tighter secret-handling practices.

## Before You Start

1. Install Terraform (v1.3+).
2. Configure AWS credentials.
3. Create a `SecureString` parameter in SSM for DB password.
4. Copy `terraform.tfvars.example` to `terraform.tfvars` and fill placeholders.

Example SSM parameter creation:

```bash
aws ssm put-parameter \
  --name "/wordpress/db_password" \
  --value "REPLACE_WITH_STRONG_DB_PASSWORD" \
  --type "SecureString" \
  --overwrite
```

## Quick Start

```bash
terraform init
terraform plan -var-file="terraform.tfvars"
terraform apply -var-file="terraform.tfvars"
```

Destroy:

```bash
terraform destroy -var-file="terraform.tfvars"
```

## Session Manager Access

- No inbound SSH rules are defined.
- EC2 instances use an IAM instance profile with `AmazonSSMManagedInstanceCore`.
- Private subnet instances reach SSM over NAT in this design.

## Monitoring Scope

- CloudWatch alarms are included for operational visibility (EC2 CPU and ALB unhealthy hosts).
- A CloudWatch log group and IAM permissions are included, but CloudWatch agent installation/configuration is left to the user.
- SNS/paging actions are intentionally not configured in this low-cost template.
- Add SNS alarm actions for production notification workflows.

## Known Limitations

- A single NAT Gateway is cost-efficient but not highly available across AZ failures.
- WordPress files are stored on instance local storage unless EFS is added.
- The database password is written into `wp-config.php` on the EC2 instance during bootstrap. This is typical for WordPress deployments but should be further hardened in stricter production environments.
- Auto Scaling can replace unhealthy instances, but downtime can still occur with only one running instance.
- Sensitive values may still appear in Terraform state.
- CloudWatch alarms do not notify operators until connected to SNS or another action target.
- This is a low-cost learning/portfolio design, not a full production HA deployment.

## Production Upgrade Path

- Enable RDS deletion protection
- Increase RDS backup retention
- Consider Multi-AZ RDS
- Always-on second EC2 instance (`desired_capacity = 2`) across AZs
- Consider encrypted AMIs
- EFS for shared `wp-content` across multiple app instances
- AWS WAF on ALB for L7 protection
- CloudFront in front of ALB for global caching and TLS edge termination

## Cost Philosophy

This project is intentionally low-cost first, with practical security and operations patterns that can be scaled into stronger production architecture.
