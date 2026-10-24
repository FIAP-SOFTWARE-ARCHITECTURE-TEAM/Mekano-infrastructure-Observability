output "state_bucket_name" {
  description = "Nome do bucket S3 do state."
  value       = aws_s3_bucket.state.bucket
}

output "lock_table_name" {
  description = "Nome da tabela DynamoDB de lock."
  value       = aws_dynamodb_table.lock.name
}

output "terraform_role_arn" {
  description = "ARN do role de Terraform (use como secret AWS_TERRAFORM_ROLE_TO_ASSUME no GitHub)."
  value       = aws_iam_role.terraform.arn
}

output "backend_config" {
  description = "Conteúdo sugerido para terraform/backend.hcl."
  value       = <<-EOT
    bucket         = "${aws_s3_bucket.state.bucket}"
    key            = "observability/terraform.tfstate"
    region         = "${var.aws_region}"
    dynamodb_table = "${aws_dynamodb_table.lock.name}"
    encrypt        = true
  EOT
}
