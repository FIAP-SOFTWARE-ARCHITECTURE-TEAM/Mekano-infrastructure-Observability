# Backend remoto do Terraform (nomes não são segredos).
# Preencha com os valores gerados por ../bootstrap (output backend_config).
bucket         = "mekano-observability-tfstate"
key            = "observability/terraform.tfstate"
region         = "us-east-1"
dynamodb_table = "mekano-observability-tflock"
encrypt        = true
