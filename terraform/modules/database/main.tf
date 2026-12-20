variable "config" { type = any }
variable "subnets" { type = list(string) }
variable "cidrs" { type = list(string) }
variable "sg" { type = string }
variable "bucket" { type = string }
variable "parameter_prefix" { type = string }
locals {
  c     = var.config
  ips   = [for cidr in var.cidrs : cidrhost(cidr, 10)]
  roles = { primary = 0, replica = 1 }
}
resource "aws_launch_template" "database" {
  for_each      = local.roles
  name          = "${local.c.prefix}-mysql-${each.key}"
  image_id      = local.c.ami
  instance_type = local.c.instance_type
  network_interfaces {
    device_index                = 0
    subnet_id                   = var.subnets[each.value]
    private_ip_address          = local.ips[each.value]
    security_groups             = [var.sg]
    associate_public_ip_address = false
    delete_on_termination       = true
  }
  iam_instance_profile { name = local.c.profile }
  metadata_options {
    http_tokens   = "required"
    http_endpoint = "enabled"
  }
  credit_specification { cpu_credits = "standard" }
  block_device_mappings {
    device_name = "/dev/sda1"
    ebs {
      encrypted             = true
      volume_size           = 12
      volume_type           = "gp3"
      delete_on_termination = true
    }
  }
  block_device_mappings {
    device_name = "/dev/sdf"
    ebs {
      encrypted             = true
      volume_size           = 10
      volume_type           = "gp3"
      delete_on_termination = true
    }
  }
  tag_specifications {
    resource_type = "volume"
    tags          = { Name = "${local.c.prefix}-mysql-${each.key}-disk", Role = each.key }
  }
  user_data = base64gzip(templatefile("${path.module}/bootstrap.sh.tftpl", {
    prefix          = local.c.prefix, region = local.c.region, role = each.key,
    server_id       = each.value + 1, primary = local.ips[0],
    param           = var.parameter_prefix, bucket = var.bucket,
    password_length = local.c.length, retention = local.c.retention,
    backup_minutes  = local.c.backup_minutes
  }))
}
resource "aws_instance" "db" {
  for_each = local.c.enabled ? local.roles : {}
  launch_template {
    id      = aws_launch_template.database[each.key].id
    version = aws_launch_template.database[each.key].latest_version
  }
  tags = { Name = "${local.c.prefix}-mysql-${each.key}", Role = "db-${each.key}" }
}
output "primary_ip" { value = local.ips[0] }
output "replica_ip" { value = local.ips[1] }
output "instances" { value = { for k, v in aws_instance.db : k => v.id } }
