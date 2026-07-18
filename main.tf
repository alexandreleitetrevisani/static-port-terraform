# 1. Criar o Bucket S3 para armazenar os ficheiros
resource "aws_s3_bucket" "website_bucket" {
  bucket = "meu-site-estatico-unico-12345" # Altere para um nome globalmente único
}

# 2. Bloquear o acesso público direto ao S3 (Segurança)
resource "aws_s3_bucket_public_access_block" "block_public" {
  bucket                  = aws_s3_bucket.website_bucket.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# 3. Identidade de Acesso do CloudFront (OAI) para ler o S3 de forma segura
resource "aws_cloudfront_origin_access_identity" "oai" {
  comment = "OAI para o site estatico"
}

# 4. Política do S3 para permitir leitura apenas do CloudFront
resource "aws_s3_bucket_policy" "allow_cloudfront" {
  bucket = aws_s3_bucket.website_bucket.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AllowCloudFrontAccess"
        Effect    = "Allow"
        Principal = {
          AWS = aws_cloudfront_origin_access_identity.oai.iam_arn
        }
        Action   = "s3:GetObject"
        Resource = "${aws_s3_bucket.website_bucket.arn}/*"
      }
    ]
  })
}

# 5. Upload automático de ficheiros da pasta local "dist"
resource "aws_s3_object" "upload_files" {
  for_each     = fileset("${path.module}/dist", "**/*")
  bucket       = aws_s3_bucket.website_bucket.id
  key          = each.value
  source       = "${path.module}/dist/${each.value}"
  content_type = lookup(
  {
    "html" = "text/html",
    "css"  = "text/css",
    "js"   = "application/javascript",
    "png"  = "image/png",
    "jpg"  = "image/jpeg"
  },
  lower(element(split(".", each.value), length(split(".", each.value)) - 1)),
  "application/octet-stream"
  )
}

# 6. Distribuição do CloudFront (CDN)
resource "aws_cloudfront_distribution" "cdn" {
  origin {
    domain_name = aws_s3_bucket.website_bucket.bucket_regional_domain_name
    origin_id   = "S3-Website-Origin"

    s3_origin_config {
      origin_access_identity = aws_cloudfront_origin_access_identity.oai.cloudfront_access_identity_path
    }
  }

  enabled             = true
  is_ipv6_enabled     = true
  default_root_object = "index.html"

  default_cache_behavior {
    allowed_methods  = ["GET", "HEAD"]
    cached_methods   = ["GET", "HEAD"]
    target_origin_id = "S3-Website-Origin"

    forwarded_values {
      query_string = false
      cookies {
        forward = "none"
      }
    }

    viewer_protocol_policy = "redirect-to-https"
    min_ttl                = 0
    default_ttl            = 3600
    max_ttl                = 86400
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }
  
  aliases = ["portfolio.alexandreleitetrevisani.space"]

  viewer_certificate {
    acm_certificate_arn      = aws_acm_certificate.cert.arn
    ssl_support_method       = "sni-only"
    minimum_protocol_version = "TLSv1.2_2021"
  }

  # ADICIONE ESTA LINHA para o CloudFront só atualizar após o SSL estar 100% ativo:
  depends_on = [aws_acm_certificate_validation.cert_validation]
}


# 1. Solicitar o Certificado SSL Gratuito (Obrigatório em us-east-1 para o CloudFront)
resource "aws_acm_certificate" "cert" {
  domain_name       = "portfolio.alexandreleitetrevisani.space"
  validation_method = "DNS"

  lifecycle {
    create_before_destroy = true
  }
}

# 2. ADICIONE ESTE BLOCO: Força o Terraform a aguardar a validação do certificado antes de prosseguir
resource "aws_acm_certificate_validation" "cert_validation" {
  certificate_arn = aws_acm_certificate.cert.arn
  validation_record_fqdns = [for record in aws_route53_record.cert_validation : record.fqdn]
}


# 2. Output das chaves CNAME que terá de colar no seu painel de domínio para validar o SSL
output "dns_validation_record" {
  value       = aws_acm_certificate.cert.domain_validation_options
  description = "Copie o Name e o Value gerados e crie um record do tipo CNAME no seu painel DNS"
}

# 1. Procurar a zona DNS que já existe no seu Route 53
data "aws_route53_zone" "primary" {
  name         = "alexandreleitetrevisani.space"
  private_zone = false
}

# 2. Criar automaticamente o registo CNAME de validação do SSL
resource "aws_route53_record" "cert_validation" {
  for_each = {
    for dvo in aws_acm_certificate.cert.domain_validation_options : dvo.domain_name => {
      name   = dvo.resource_record_name
      record = dvo.resource_record_value
      type   = dvo.resource_record_type
    }
  }

  allow_overwrite = true
  name            = each.value.name
  records         = [each.value.record]
  ttl             = 60
  type            = each.value.type
  zone_id         = data.aws_route53_zone.primary.zone_id
}

# 3. Criar automaticamente o apontamento do subdomínio 'portfolio' para o CloudFront
resource "aws_route53_record" "portfolio" {
  zone_id = data.aws_route53_zone.primary.zone_id
  name    = "portfolio.alexandreleitetrevisani.space"
  type    = "A" # Usar Alias (A) é mais rápido e gratuito no Route 53

  alias {
    name                   = aws_cloudfront_distribution.cdn.domain_name
    zone_id                = aws_cloudfront_distribution.cdn.hosted_zone_id
    evaluate_target_health = false
  }
}

# 1. Criar o Utilizador IAM para o GitHub Actions
resource "aws_iam_user" "github_actions" {
  name = "github-actions-portfolio-deployer"
}

# 2. Criar as Chaves de Acesso Permanentes para este utilizador
resource "aws_iam_access_key" "github_actions_key" {
  user = aws_iam_user.github_actions.name
  # ADICIONE ESTE BLOCO:
  lifecycle {
    create_before_destroy = true
  }
}

# 3. Criar a Política de Permissões (Apenas S3 e CloudFront deste projeto)
resource "aws_iam_user_policy" "github_actions_policy" {
  name = "portfolio-deploy-policy"
  user = aws_iam_user.github_actions.name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "s3:PutObject",
          "s3:GetObject",
          "s3:ListBucket",
          "s3:DeleteObject"
        ]
        Resource = [
          aws_s3_bucket.website_bucket.arn,
          "${aws_s3_bucket.website_bucket.arn}/*"
        ]
      },
      {
        Effect = "Allow"
        Action = [
          "cloudfront:CreateInvalidation"
        ]
        Resource = aws_cloudfront_distribution.cdn.arn
      }
    ]
  })
}

