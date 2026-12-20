variable "config" { type = any }
locals {
  c     = var.config
  tiers = { public = [1, 2], app = [11, 12], db = [21, 22] }
  subnets = merge([for tier, numbers in local.tiers : {
    for i, number in numbers : "${tier}-${i}" => { tier = tier, zone = local.c.zones[i], cidr = cidrsubnet(local.c.cidr, 8, number) }
  }]...)
}
resource "aws_vpc" "main" {
  cidr_block           = local.c.cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = { Name = "${local.c.prefix}-vpc" }
}
resource "aws_subnet" "tier" {
  for_each                = local.subnets
  vpc_id                  = aws_vpc.main.id
  cidr_block              = each.value.cidr
  availability_zone       = each.value.zone
  map_public_ip_on_launch = false
  tags                    = { Name = "${local.c.prefix}-${each.key}", Tier = each.value.tier }
}
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = "${local.c.prefix}-igw" }
}
resource "aws_eip" "nat" {
  count  = local.c.enabled ? 1 : 0
  domain = "vpc"
  tags   = { Name = "${local.c.prefix}-nat-eip" }
}
resource "aws_nat_gateway" "main" {
  count         = local.c.enabled ? 1 : 0
  allocation_id = aws_eip.nat[0].id
  subnet_id     = aws_subnet.tier["public-0"].id
  depends_on    = [aws_internet_gateway.main]
  tags          = { Name = "${local.c.prefix}-nat" }
}
resource "aws_route_table" "tier" {
  for_each = local.tiers
  vpc_id   = aws_vpc.main.id
  tags     = { Name = "${local.c.prefix}-${each.key}-rt" }
}
resource "aws_route" "public" {
  route_table_id         = aws_route_table.tier["public"].id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.main.id
}
resource "aws_route" "private" {
  for_each               = local.c.enabled ? toset(["app", "db"]) : toset([])
  route_table_id         = aws_route_table.tier[each.key].id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.main[0].id
}
resource "aws_route_table_association" "tier" {
  for_each       = local.subnets
  route_table_id = aws_route_table.tier[each.value.tier].id
  subnet_id      = aws_subnet.tier[each.key].id
}
resource "aws_network_acl" "db" {
  vpc_id     = aws_vpc.main.id
  subnet_ids = [for i in range(2) : aws_subnet.tier["db-${i}"].id]
  tags       = { Name = "${local.c.prefix}-db-nacl" }
}
resource "aws_network_acl_rule" "db_ingress" {
  for_each       = { for i, key in ["app-0", "app-1", "db-0", "db-1"] : key => i }
  network_acl_id = aws_network_acl.db.id
  rule_number    = 100 + each.value
  egress         = false
  protocol       = "tcp"
  rule_action    = "allow"
  cidr_block     = local.subnets[each.key].cidr
  from_port      = 3306
  to_port        = 3306
}
resource "aws_network_acl_rule" "response" {
  network_acl_id = aws_network_acl.db.id
  rule_number    = 200
  egress         = false
  protocol       = "tcp"
  rule_action    = "allow"
  cidr_block     = "0.0.0.0/0"
  from_port      = 1024
  to_port        = 65535
}
resource "aws_network_acl_rule" "egress" {
  network_acl_id = aws_network_acl.db.id
  rule_number    = 100
  egress         = true
  protocol       = "-1"
  rule_action    = "allow"
  cidr_block     = "0.0.0.0/0"
}
output "vpc_id" { value = aws_vpc.main.id }
output "public_subnets" { value = [for i in range(2) : aws_subnet.tier["public-${i}"].id] }
output "app_subnets" { value = [for i in range(2) : aws_subnet.tier["app-${i}"].id] }
output "db_subnets" { value = [for i in range(2) : aws_subnet.tier["db-${i}"].id] }
output "app_cidrs" { value = [for i in range(2) : local.subnets["app-${i}"].cidr] }
output "db_cidrs" { value = [for i in range(2) : local.subnets["db-${i}"].cidr] }
