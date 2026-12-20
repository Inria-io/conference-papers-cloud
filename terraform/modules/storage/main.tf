variable "config" { type = any }
locals {
  c = var.config
}
# Learner Lab denies GetBucketObjectLockConfiguration, which the AWS provider
# invokes when refreshing aws_s3_bucket. Manage only the base bucket through
# the permitted S3 API calls; security and retention stay in native AWS resources.
resource "terraform_data" "bucket" {
  input = {
    name    = "${local.c.prefix}-${local.c.account}"
    region  = local.c.region
    account = local.c.account
    prefix  = local.c.prefix
    script  = "${path.module}/manage_bucket.py"
  }
  provisioner "local-exec" {
    interpreter = ["python"]
    command     = self.input.script
    environment = {
      PROJECT_BUCKET_ACTION  = "ensure"
      PROJECT_BUCKET_NAME    = self.input.name
      PROJECT_BUCKET_REGION  = self.input.region
      PROJECT_BUCKET_ACCOUNT = self.input.account
      PROJECT_BUCKET_PREFIX  = self.input.prefix
    }
  }
  provisioner "local-exec" {
    when        = destroy
    interpreter = ["python"]
    command     = self.input.script
    environment = {
      PROJECT_BUCKET_ACTION  = "delete"
      PROJECT_BUCKET_NAME    = self.input.name
      PROJECT_BUCKET_REGION  = self.input.region
      PROJECT_BUCKET_ACCOUNT = self.input.account
      PROJECT_BUCKET_PREFIX  = self.input.prefix
    }
  }
}
resource "aws_s3_bucket_public_access_block" "data" {
  bucket                  = terraform_data.bucket.output.name
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}
resource "aws_s3_bucket_versioning" "data" {
  bucket = terraform_data.bucket.output.name
  versioning_configuration { status = "Enabled" }
}
resource "aws_s3_bucket_server_side_encryption_configuration" "data" {
  bucket = terraform_data.bucket.output.name
  rule {
    apply_server_side_encryption_by_default { sse_algorithm = "AES256" }
  }
}
resource "aws_s3_bucket_lifecycle_configuration" "data" {
  bucket     = terraform_data.bucket.output.name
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
output "bucket" { value = terraform_data.bucket.output.name }
output "repository" { value = aws_ecr_repository.app.repository_url }
