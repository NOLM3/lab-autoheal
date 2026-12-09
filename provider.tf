provider "aws" {
  region = var.aws_region

  # Etiquetas que se propagan a todos los recursos que las admiten.
  default_tags {
    tags = local.common_tags
  }
}
