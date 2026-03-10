variable "aws_region" {
  description = "AWS region"
  type        = string
  default     = "us-east-1"
}

variable "vpc_cidr" {
  description = "VPC CIDR block"
  type        = string
  default     = "10.0.0.0/16"
}

variable "public_subnet_cidr" {
  description = "Primary public subnet CIDR (ALB/NAT placement)"
  type        = string
  default     = "10.0.1.0/24"
}

variable "public_subnet_b_cidr" {
  description = "Secondary public subnet CIDR in a second AZ for ALB resilience"
  type        = string
  default     = "10.0.3.0/24"
}

variable "private_subnet_cidr" {
  description = "Primary private subnet CIDR for WordPress EC2 and RDS"
  type        = string
  default     = "10.0.2.0/24"
}

variable "private_subnet_b_cidr" {
  description = "Secondary private subnet CIDR in a second AZ for WordPress EC2 and RDS"
  type        = string
  default     = "10.0.4.0/24"
}

variable "instance_type" {
  description = "EC2 instance type for WordPress (keep small for low-cost)"
  type        = string
  default     = "t3.micro"
}

variable "min_size" { type = number; default = 1 }
variable "max_size" { type = number; default = 2 }
variable "desired_capacity" { type = number; default = 1 }

variable "db_name" { type = string; default = "wordpress" }
variable "db_username" { type = string; default = "wpadmin" }

# Instead of storing DB passwords in Terraform variables, point to an SSM Parameter Store
# SecureString name that contains the DB password. This keeps secrets out of Git
# and example variable files, but Terraform state may still contain sensitive values
# depending on how resources and data sources are evaluated.
variable "db_password_ssm_parameter" {
  description = "SSM Parameter Store name (SecureString) that holds the DB password"
  type        = string
  default     = "/wordpress/db_password"
}

# ACM certificate ARN placeholder for HTTPS on the ALB.
variable "certificate_arn" {
  description = "ACM certificate ARN to use for ALB HTTPS listener (placeholder)"
  type        = string
  default     = "arn:aws:acm:REPLACE_REGION:REPLACE_ACCOUNT:certificate/REPLACE_CERT"
}

variable "domain_name" {
  description = "Optional DNS name for WordPress (placeholder, used for documentation/DNS records)"
  type        = string
  default     = "wordpress.example.com"
}
