output "vpc_id" {
  description = "ID de la VPC."
  value       = module.network.vpc_id
}

output "subnet_cidrs" {
  description = "CIDR de las subredes públicas."
  value       = local.subnet_cidrs
}

output "alb_dns_name" {
  description = "DNS del ALB."
  value       = module.app.alb_dns_name
}

output "app_url" {
  description = "URL HTTP de la app a través del ALB."
  value       = "http://${module.app.alb_dns_name}"
}

output "target_group_arn" {
  description = "ARN del Target Group."
  value       = module.app.target_group_arn
}

output "asg_name" {
  description = "Nombre del ASG (null si habilitar_asg = false)."
  value       = module.app.asg_name
}

output "capacidad" {
  description = "Capacidad declarada y reserva frente al límite de la cuenta."
  value = {
    minima  = var.min_capacity
    maxima  = var.max_capacity
    reserva = var.replacement_reserve
    limite  = var.instance_limit
  }
}

output "cpu_target" {
  description = "Objetivo de CPU promedio de la política."
  value       = var.cpu_target
}

output "launch_template" {
  description = "ID y última versión del Launch Template."
  value       = module.app.launch_template
}

output "dashboard_name" {
  description = "Nombre del dashboard de CloudWatch."
  value       = module.app.dashboard_name
}

output "ami_id" {
  description = "AMI Ubuntu 24.04 resuelta."
  value       = module.app.ami_id
}

output "user_data_gzip_bytes" {
  description = "Tamaño del user_data comprimido (límite EC2: 16 KiB)."
  value       = module.app.user_data_gzip_bytes
}

output "build_ref" {
  description = "Commit desplegado."
  value       = var.build_ref
}

output "app_version" {
  description = "Versión desplegada de la app."
  value       = var.app_version
}
