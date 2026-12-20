variable "config" { type = any }
variable "vpc_id" { type = string }
variable "app_cidrs" { type = list(string) }
variable "db_cidrs" { type = list(string) }
locals {
  c                = var.config
  names            = toset(["lb", "app", "db"])
  secrets          = toset(["db-admin", "db-rw", "db-ro", "replication", "app-key", "k3s-token"])
  parameter_prefix = "/${local.c.prefix}"
}
resource "aws_security_group" "tier" {
  for_each = local.names
  name     = "${local.c.prefix}-${each.key}-sg"
  vpc_id   = var.vpc_id
  tags     = { Name = "${local.c.prefix}-${each.key}-sg" }
}
resource "aws_vpc_security_group_ingress_rule" "public" {
  for_each          = toset(["80", "443"])
  security_group_id = aws_security_group.tier["lb"].id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = tonumber(each.key)
  to_port           = tonumber(each.key)
}
resource "aws_vpc_security_group_ingress_rule" "app" {
  security_group_id            = aws_security_group.tier["app"].id
  referenced_security_group_id = aws_security_group.tier["lb"].id
  ip_protocol                  = "tcp"
  from_port                    = 30080
  to_port                      = 30080
}
resource "aws_vpc_security_group_ingress_rule" "cluster_tcp" {
  for_each                     = toset(["6443", "10250"])
  security_group_id            = aws_security_group.tier["app"].id
  referenced_security_group_id = aws_security_group.tier["app"].id
  ip_protocol                  = "tcp"
  from_port                    = tonumber(each.key)
  to_port                      = tonumber(each.key)
}
resource "aws_vpc_security_group_ingress_rule" "flannel" {
  security_group_id            = aws_security_group.tier["app"].id
  referenced_security_group_id = aws_security_group.tier["app"].id
  ip_protocol                  = "udp"
  from_port                    = 8472
  to_port                      = 8472
}
resource "aws_vpc_security_group_ingress_rule" "db" {
  for_each                     = toset(["app", "db"])
  security_group_id            = aws_security_group.tier["db"].id
  referenced_security_group_id = aws_security_group.tier[each.key].id
  ip_protocol                  = "tcp"
  from_port                    = 3306
  to_port                      = 3306
}
resource "aws_vpc_security_group_egress_rule" "out" {
  for_each          = toset(["app", "db"])
  security_group_id = aws_security_group.tier[each.key].id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}
resource "random_password" "secret" {
  for_each         = local.secrets
  length           = 40
  special          = true
  override_special = "!_+-"
  min_upper        = 2
  min_lower        = 2
  min_numeric      = 2
  min_special      = 2
}
resource "aws_ssm_parameter" "secret" {
  for_each = local.secrets
  name     = "${local.parameter_prefix}/${each.key}"
  type     = "SecureString"
  value    = random_password.secret[each.key].result
  tags     = { Name = "${local.c.prefix}-${each.key}" }
}
output "app_sg" { value = aws_security_group.tier["app"].id }
output "db_sg" { value = aws_security_group.tier["db"].id }
output "lb_sg" { value = aws_security_group.tier["lb"].id }
output "parameter_prefix" { value = local.parameter_prefix }

resource "aws_vpc_security_group_egress_rule" "lb_app" {
  security_group_id            = aws_security_group.tier["lb"].id
  referenced_security_group_id = aws_security_group.tier["app"].id
  ip_protocol                  = "tcp"
  from_port                    = 30080
  to_port                      = 30080
}
