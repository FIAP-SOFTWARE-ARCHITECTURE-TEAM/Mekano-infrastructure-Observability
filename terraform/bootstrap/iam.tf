# Role OIDC assumido pelo GitHub Actions para rodar o Terraform (terraform.yml).
# Vive no bootstrap (state local) de propósito: o destroy da infraestrutura
# principal NUNCA pode apagar a própria role que o workflow usa para autenticar
# — senão o próximo destroy/plan via Actions fica sem credenciais.
data "aws_iam_openid_connect_provider" "github" {
  url = "https://token.actions.githubusercontent.com"
}

resource "aws_iam_role" "terraform" {
  name        = var.terraform_role_name
  description = "Role assumido pelo GitHub Actions (OIDC) para executar o Terraform."

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = data.aws_iam_openid_connect_provider.github.arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
            "token.actions.githubusercontent.com:sub" = var.github_oidc_subject
          }
        }
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "terraform" {
  count = length(var.terraform_role_policy_arns)

  role       = aws_iam_role.terraform.name
  policy_arn = var.terraform_role_policy_arns[count.index]
}
