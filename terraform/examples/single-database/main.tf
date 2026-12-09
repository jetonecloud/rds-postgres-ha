# One Multi-AZ PostgreSQL database with daily and monthly backups, in a
# VPC you already have. Everything else is the module defaults.

module "postgres" {
  source = "../../modules/postgres"

  identifier                 = var.identifier
  vpc_id                     = var.vpc_id
  subnet_ids                 = var.private_subnet_ids
  allowed_security_group_ids = var.app_security_group_ids
  instance_class             = var.instance_class
}

module "backup" {
  source = "../../modules/backup"

  name          = "${var.identifier}-db"
  resource_arns = [module.postgres.arn]
}
