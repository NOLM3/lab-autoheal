output "alb_dns_name" {
  description = "DNS del ALB."
  value       = aws_lb.this.dns_name
}

output "target_group_arn" {
  description = "ARN del Target Group."
  value       = aws_lb_target_group.this.arn
}

output "asg_name" {
  description = "Nombre del ASG o null en la etapa 1."
  value       = var.habilitar_asg ? aws_autoscaling_group.this[0].name : null
}

output "launch_template" {
  description = "ID y última versión del Launch Template."
  value = {
    id             = aws_launch_template.this.id
    latest_version = aws_launch_template.this.latest_version
  }
}

output "dashboard_name" {
  description = "Nombre del dashboard."
  value       = aws_cloudwatch_dashboard.this.dashboard_name
}

output "ami_id" {
  description = "AMI usada."
  value       = data.aws_ami.ubuntu.id
}

output "user_data_gzip_bytes" {
  description = "Bytes del user_data comprimido (antes de base64)."
  value       = floor(length(local.user_data_gzip_b64) * 3 / 4)
}
