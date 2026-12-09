terraform {
  required_version = ">= 1.7.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.0.0, < 7.0.0"
    }
  }

  # Keep state in an encrypted, access-controlled backend. State holds the
  # database endpoint and secret ARN (not the password).
  # backend "s3" {}
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      ManagedBy = "terraform"
      Source    = "github.com/jetonecloud/rds-postgres-ha"
    }
  }
}

# The region backups are copied to. Pick one far enough away that one
# event does not take out both.
provider "aws" {
  alias  = "dr"
  region = var.dr_region

  default_tags {
    tags = {
      ManagedBy = "terraform"
      Source    = "github.com/jetonecloud/rds-postgres-ha"
    }
  }
}
