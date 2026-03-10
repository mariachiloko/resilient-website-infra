provider "aws" {
  region = var.aws_region
}

terraform {
  # Optional: configure remote state backend before running terraform init.
  # This template defaults to local state for simplicity.
  backend "s3" {
    # Optional: configure a backend. Disabled by default in this template.
    # bucket = "REPLACE_WITH_YOUR_BUCKET"
    # key    = "terraform/state"
    # region = var.aws_region
  }
}
