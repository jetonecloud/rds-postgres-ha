variable "region" {
  description = "AWS region."
  type        = string
  default     = "us-east-1"
}

variable "identifier" {
  description = "Database identifier. Put the environment in it."
  type        = string
  default     = "staging-app"
}

variable "vpc_id" {
  description = "VPC to put the database in."
  type        = string
}

variable "private_subnet_ids" {
  description = "Private subnets in at least two Availability Zones."
  type        = list(string)
}

variable "app_security_group_ids" {
  description = "Security groups of whatever connects to the database: ECS tasks, EC2 instances, Lambda functions."
  type        = list(string)
}

variable "instance_class" {
  description = "Instance class. Doubled by Multi-AZ."
  type        = string
  default     = "db.t4g.medium"
}
