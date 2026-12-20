variable "config" { type = any }
locals {
  c = var.config
}
resource "aws_s3_bucket" "data" {
  bucket        = "${local.c.prefix}-${local.c.account}"
  force_destroy = true
}
resource "aws_s3_bucket_public_access_block" "data" {
  bucket                  = aws_s3_bucket.data.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}
resource "aws_s3_bucket_versioning" "data" {
  bucket = aws_s3_bucket.data.id
  versioning_configuration { status = "Enabled" }
}
resource "aws_s3_bucket_server_side_encryption_configuration" "data" {
  bucket = aws_s3_bucket.data.id
  rule {
    apply_server_side_encryption_by_default { sse_algorithm = "AES256" }
  }
}
resource "aws_s3_bucket_lifecycle_configuration" "data" {
  bucket     = aws_s3_bucket.data.id
  depends_on = [aws_s3_bucket_versioning.data]
  rule {
    id     = "attachments"
    status = "Enabled"
    filter { prefix = "items/" }
    noncurrent_version_expiration { noncurrent_days = local.c.retention }
    transition {
      days          = 30
      storage_class = "STANDARD_IA"
    }
  }
  rule {
    id     = "backup-retention"
    status = "Enabled"
    filter { prefix = "backups/" }
    expiration { days = local.c.retention }
    noncurrent_version_expiration { noncurrent_days = local.c.retention }
  }
}
resource "aws_ecr_repository" "app" {
  name                 = "${local.c.prefix}-app"
  image_tag_mutability = "IMMUTABLE"
  force_delete         = true
  image_scanning_configuration { scan_on_push = true }
}
output "bucket" { value = aws_s3_bucket.data.id }
output "repository" { value = aws_ecr_repository.app.repository_url }
