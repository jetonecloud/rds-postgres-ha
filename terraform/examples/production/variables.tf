variable "region" {
  description = "AWS region for the database."
  type        = string
  default     = "us-east-1"
}

variable "dr_region" {
  description = "Region every backup is copied to."
  type        = string
  default     = "us-west-2"
}

variable "identifier" {
  description = "Database identifier. Put the environment in it."
  type        = string
  default     = "prod-app"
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
  description = "Security groups of whatever connects to the database."
  type        = list(string)
}

variable "instance_class" {
  description = "Instance class. Doubled by Multi-AZ. A non-burstable class avoids CPU credit surprises under steady load."
  type        = string
  default     = "db.m7g.large"
}

variable "allocated_storage" {
  description = "Initial storage in GiB."
  type        = number
  default     = 100
}

variable "max_allocated_storage" {
  description = "Storage autoscaling ceiling in GiB."
  type        = number
  default     = 500
}

variable "alert_email" {
  description = "Email address subscribed to the alerts topic. AWS sends a confirmation link first. Null subscribes nobody; add your own chat or paging integration to the topic."
  type        = string
  default     = null
}
