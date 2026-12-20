variable "config" { type = any }
variable "app_subnets" { type = list(string) }
variable "app_cidrs" { type = list(string) }
variable "public_subnets" { type = list(string) }
variable "vpc_id" { type = string }
variable "app_sg" { type = string }
variable "lb_sg" { type = string }
variable "bucket" { type = string }
variable "repository" { type = string }
variable "parameter_prefix" { type = string }
variable "db_host" { type = string }
locals {
  c         = var.config
  server_ip = cidrhost(var.app_cidrs[0], 10)
}
resource "aws_launch_template" "node" {
  for_each      = toset(["server", "agent"])
  name          = "${local.c.prefix}-k3s-${each.key}"
  image_id      = local.c.ami
  instance_type = local.c.instance_type
  network_interfaces {
    device_index                = 0
    subnet_id                   = each.key == "server" ? var.app_subnets[0] : null
    private_ip_address          = each.key == "server" ? local.server_ip : null
    security_groups             = [var.app_sg]
    associate_public_ip_address = false
    delete_on_termination       = true
  }
  iam_instance_profile { name = local.c.profile }
  metadata_options {
    http_tokens                 = "required"
    http_endpoint               = "enabled"
    http_put_response_hop_limit = 2
  }
  credit_specification { cpu_credits = "standard" }
  block_device_mappings {
    device_name = "/dev/sda1"
    ebs {
      encrypted             = true
      volume_size           = 16
      volume_type           = "gp3"
      delete_on_termination = true
    }
  }
  tag_specifications {
    resource_type = "volume"
    tags          = { Name = "${local.c.prefix}-k3s-${each.key}-disk" }
  }
  user_data = base64gzip(templatefile("${path.module}/bootstrap.sh.tftpl", {
    prefix    = local.c.prefix, region = local.c.region, role = each.key,
    server_ip = local.server_ip, param = var.parameter_prefix,
    bucket    = var.bucket, repository = var.repository,
    db_host   = var.db_host, theme = local.c.theme,
    hpa       = local.c.hpa, password_length = local.c.length
  }))
}
resource "aws_instance" "server" {
  count = local.c.enabled ? 1 : 0
  launch_template {
    id      = aws_launch_template.node["server"].id
    version = aws_launch_template.node["server"].latest_version
  }
  tags = { Name = "${local.c.prefix}-k3s-server", Role = "k3s-server" }
}
resource "aws_lb" "app" {
  count                      = local.c.enabled ? 1 : 0
  name                       = "${local.c.prefix}-lb"
  internal                   = false
  load_balancer_type         = "application"
  security_groups            = [var.lb_sg]
  subnets                    = var.public_subnets
  drop_invalid_header_fields = true
}
resource "aws_lb_target_group" "app" {
  count                = local.c.enabled ? 1 : 0
  name                 = "${local.c.prefix}-tg"
  vpc_id               = var.vpc_id
  port                 = 30080
  protocol             = "HTTP"
  target_type          = "instance"
  deregistration_delay = 20
  health_check {
    path                = "/readyz"
    matcher             = "200"
    interval            = 15
    healthy_threshold   = 2
    unhealthy_threshold = 2
  }
}
resource "aws_autoscaling_group" "agents" {
  count                     = local.c.enabled ? 1 : 0
  name                      = "${local.c.prefix}-workers"
  min_size                  = 2
  desired_capacity          = 2
  max_size                  = 4
  vpc_zone_identifier       = var.app_subnets
  target_group_arns         = [aws_lb_target_group.app[0].arn]
  health_check_type         = "EC2"
  health_check_grace_period = 300
  default_instance_warmup   = 180
  launch_template {
    id      = aws_launch_template.node["agent"].id
    version = aws_launch_template.node["agent"].latest_version
  }
  tag {
    key                 = "Name"
    value               = "${local.c.prefix}-k3s-agent"
    propagate_at_launch = true
  }
  tag {
    key                 = "Project"
    value               = local.c.prefix
    propagate_at_launch = true
  }
  lifecycle { ignore_changes = [desired_capacity] }
  depends_on = [aws_instance.server]
}
resource "aws_autoscaling_policy" "cpu" {
  count                  = local.c.enabled ? 1 : 0
  name                   = "${local.c.prefix}-steady-cpu"
  policy_type            = "TargetTrackingScaling"
  autoscaling_group_name = aws_autoscaling_group.agents[0].name
  target_tracking_configuration {
    predefined_metric_specification { predefined_metric_type = "ASGAverageCPUUtilization" }
    target_value = local.c.node_target
  }
}
resource "tls_private_key" "cert" {
  count     = local.c.enabled ? 1 : 0
  algorithm = "RSA"
  rsa_bits  = 2048
}
resource "tls_self_signed_cert" "cert" {
  count           = local.c.enabled ? 1 : 0
  private_key_pem = tls_private_key.cert[0].private_key_pem
  subject { common_name = aws_lb.app[0].dns_name }
  dns_names             = [aws_lb.app[0].dns_name]
  validity_period_hours = 720
  allowed_uses          = ["digital_signature", "key_encipherment", "server_auth"]
}
resource "aws_acm_certificate" "cert" {
  count            = local.c.enabled ? 1 : 0
  private_key      = tls_private_key.cert[0].private_key_pem
  certificate_body = tls_self_signed_cert.cert[0].cert_pem
}
resource "aws_lb_listener" "https" {
  count             = local.c.enabled ? 1 : 0
  load_balancer_arn = aws_lb.app[0].arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = aws_acm_certificate.cert[0].arn
  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app[0].arn
  }
}
resource "aws_lb_listener" "http" {
  count             = local.c.enabled ? 1 : 0
  load_balancer_arn = aws_lb.app[0].arn
  port              = 80
  protocol          = "HTTP"
  default_action {
    type = "redirect"
    redirect {
      port        = "443"
      protocol    = "HTTPS"
      status_code = "HTTP_301"
    }
  }
}
output "endpoint" { value = try("https://${aws_lb.app[0].dns_name}", null) }
output "server_id" { value = try(aws_instance.server[0].id, null) }
output "asg" { value = try(aws_autoscaling_group.agents[0].name, null) }
output "alb_suffix" { value = try(aws_lb.app[0].arn_suffix, null) }
output "target_suffix" { value = try(aws_lb_target_group.app[0].arn_suffix, null) }
