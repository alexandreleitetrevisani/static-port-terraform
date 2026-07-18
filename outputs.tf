output "website_url" {
  value       = "https://${aws_cloudfront_distribution.cdn.domain_name}"
  description = "URL pública para aceder à sua página estática"
}

output "github_actions_aws_access_key_id" {
  value     = aws_iam_access_key.github_actions_key.id
  sensitive = false # Mude para true em produção se preferir ocultar
}

output "github_actions_aws_secret_access_key" {
  value     = aws_iam_access_key.github_actions_key.secret
  sensitive = true # O Terraform oculta por segurança; veremos como ler abaixo
}

output "cloudfront_distribution_id" {
  value       = aws_cloudfront_distribution.cdn.id
  description = "ID da distribuição do CloudFront"
}

