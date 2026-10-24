# Backend remoto do Terraform (nomes não são segredos).
# Preencha com os valores gerados por ../bootstrap (output backend_config).
bucket         = "observability-stack-tfstate-giovanni-admin"
key            = "observability/terraform.tfstate"
region         = "us-east-2"
dynamodb_table = "observability-stack-tflock"
encrypt        = true
