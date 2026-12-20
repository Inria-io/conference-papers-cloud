mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = { account_id = "123456789012" }
  }
  mock_data "aws_availability_zones" {
    defaults = { names = ["us-east-1a", "us-east-1b"] }
  }
  mock_data "aws_ami" {
    defaults = { id = "ami-0123456789abcdef0" }
  }
}
mock_provider "random" {}
mock_provider "tls" {}

run "full_architecture_plan" {
  command = plan
  variables {
    enable_compute = true
  }

  assert {
    condition     = output.db_primary_ip == "10.101.21.10" && output.db_replica_ip == "10.101.22.10"
    error_message = "Database instances must use variant private subnets."
  }
  assert {
    condition     = length(output.zones) == 2
    error_message = "Two availability zones are required."
  }
}
