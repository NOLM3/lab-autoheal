locals {
  alb_dim = aws_lb.this.arn_suffix
  tg_dim  = aws_lb_target_group.this.arn_suffix
}

# Alarma informativa (sin acciones): hay al menos un destino enfermo.
# La remediación NO depende de esta alarma: la ejecuta el ASG por salud ELB.
resource "aws_cloudwatch_metric_alarm" "unhealthy_hosts" {
  #checkov:skip=CKV_AWS_319:Alarma informativa por diseño; la acción la ejecuta el ASG por salud ELB.
  alarm_name          = "${var.name}-unhealthy-hosts"
  alarm_description   = "Informativa: destinos unhealthy en el Target Group (el ASG reemplaza por salud ELB)."
  namespace           = "AWS/ApplicationELB"
  metric_name         = "UnHealthyHostCount"
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "missing"
  actions_enabled     = false

  dimensions = {
    LoadBalancer = local.alb_dim
    TargetGroup  = local.tg_dim
  }
}

# Alarma informativa: errores 5XX devueltos por las instancias.
resource "aws_cloudwatch_metric_alarm" "target_5xx" {
  #checkov:skip=CKV_AWS_319:Alarma informativa por diseño; no dispara acciones.
  alarm_name          = "${var.name}-target-5xx"
  alarm_description   = "Informativa: respuestas 5XX de las instancias (p. ej. falla controlada)."
  namespace           = "AWS/ApplicationELB"
  metric_name         = "HTTPCode_Target_5XX_Count"
  statistic           = "Sum"
  period              = 60
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  actions_enabled     = false

  dimensions = {
    LoadBalancer = local.alb_dim
    TargetGroup  = local.tg_dim
  }
}

resource "aws_cloudwatch_dashboard" "this" {
  dashboard_name = "${var.name}-dashboard"

  dashboard_body = jsonencode({
    widgets = [
      {
        type = "metric", x = 0, y = 0, width = 12, height = 6
        properties = {
          title   = "Demanda: CPU promedio del ASG (%) — objetivo ${var.cpu_target}"
          region  = var.aws_region
          view    = "timeSeries"
          stat    = "Average"
          period  = 60
          metrics = [["AWS/EC2", "CPUUtilization", "AutoScalingGroupName", var.asg_name]]
          annotations = {
            horizontal = [{ label = "objetivo", value = var.cpu_target }]
          }
          yAxis = { left = { min = 0, max = 100 } }
        }
      },
      {
        type = "metric", x = 12, y = 0, width = 12, height = 6
        properties = {
          title  = "Capacidad del ASG (instancias)"
          region = var.aws_region
          view   = "timeSeries"
          stat   = "Maximum"
          period = 60
          metrics = [
            ["AWS/AutoScaling", "GroupDesiredCapacity", "AutoScalingGroupName", var.asg_name],
            [".", "GroupInServiceInstances", ".", "."],
            [".", "GroupPendingInstances", ".", "."],
            [".", "GroupTerminatingInstances", ".", "."],
          ]
        }
      },
      {
        type = "metric", x = 0, y = 6, width = 12, height = 6
        properties = {
          title  = "Salud de destinos (Target Group)"
          region = var.aws_region
          view   = "timeSeries"
          stat   = "Maximum"
          period = 60
          metrics = [
            ["AWS/ApplicationELB", "HealthyHostCount", "TargetGroup", local.tg_dim, "LoadBalancer", local.alb_dim],
            [".", "UnHealthyHostCount", ".", ".", ".", "."],
          ]
        }
      },
      {
        type = "metric", x = 12, y = 6, width = 12, height = 6
        properties = {
          title  = "Peticiones y errores 5XX de destinos"
          region = var.aws_region
          view   = "timeSeries"
          stat   = "Sum"
          period = 60
          metrics = [
            ["AWS/ApplicationELB", "RequestCount", "TargetGroup", local.tg_dim, "LoadBalancer", local.alb_dim],
            [".", "HTTPCode_Target_5XX_Count", ".", ".", ".", "."],
          ]
        }
      },
      {
        type = "alarm", x = 0, y = 12, width = 24, height = 3
        properties = {
          title = "Alarmas informativas (sin acción)"
          alarms = [
            aws_cloudwatch_metric_alarm.unhealthy_hosts.arn,
            aws_cloudwatch_metric_alarm.target_5xx.arn,
          ]
        }
      },
    ]
  })
}
