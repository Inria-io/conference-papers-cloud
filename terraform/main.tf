data "aws_caller_identity" "current" {}
data "aws_availability_zones" "available" {
  state = "available"
}
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"]
  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }
  filter {
    name   = "architecture"
    values = ["x86_64"]
  }
}
locals {
  config = {
    prefix         = var.resource_prefix
    region         = var.region
    account        = data.aws_caller_identity.current.account_id
    cidr           = var.vpc_cidr
    zones          = slice(data.aws_availability_zones.available.names, 0, 2)
    instance_type  = var.instance_type
    profile        = var.instance_profile
    ami            = data.aws_ami.ubuntu.id
    retention      = var.backup_retention_days
    length         = var.password_min_length
    require_symbol = var.password_require_symbol
    hpa            = var.hpa_cpu_target
    cpu_alert      = var.alert_cpu_pct
    error_alert    = var.alert_5xx_per_min
    budget         = var.monthly_budget_usd
    backup_minutes = floor(var.rpo_minutes / 2)
    theme          = var.theme
    node_target    = var.alert_cpu_pct - 5
    enabled        = var.enable_compute
  }
}
module "network" {
  source = "./modules/network"
  config = local.config
}
module "security" {
  source    = "./modules/security"
  config    = local.config
  vpc_id    = module.network.vpc_id
  app_cidrs = module.network.app_cidrs
  db_cidrs  = module.network.db_cidrs
}
module "storage" {
  source = "./modules/storage"
  config = local.config
}
module "database" {
  source           = "./modules/database"
  config           = local.config
  subnets          = module.network.db_subnets
  cidrs            = module.network.db_cidrs
  sg               = module.security.db_sg
  bucket           = module.storage.bucket
  parameter_prefix = module.security.parameter_prefix
  depends_on       = [module.network, module.security, module.storage]
}
module "cluster" {
  source           = "./modules/cluster"
  config           = local.config
  app_subnets      = module.network.app_subnets
  app_cidrs        = module.network.app_cidrs
  public_subnets   = module.network.public_subnets
  vpc_id           = module.network.vpc_id
  app_sg           = module.security.app_sg
  lb_sg            = module.security.lb_sg
  bucket           = module.storage.bucket
  repository       = module.storage.repository
  parameter_prefix = module.security.parameter_prefix
  db_host          = module.database.primary_ip
  depends_on       = [module.network, module.security, module.storage, module.database]
}
module "monitoring" {
  source            = "./modules/monitoring"
  config            = local.config
  alb_arn_suffix    = module.cluster.alb_suffix
  target_arn_suffix = module.cluster.target_suffix
  asg               = module.cluster.asg
}
