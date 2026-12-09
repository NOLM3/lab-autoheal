# AMI oficial de Canonical: Ubuntu Server 24.04 LTS x86_64 (trae Python 3.12).
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"]

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }

  filter {
    name   = "architecture"
    values = ["x86_64"]
  }
}

locals {
  # Configuración no secreta que la app lee en /etc/lab-autoheal/config.json.
  app_config = {
    project          = var.name
    app_version      = var.app_version
    build            = var.build_ref
    aws_region       = var.aws_region
    asg_name         = var.asg_name
    max_load_seconds = var.max_load_seconds
    max_workers      = var.max_workers
  }

  user_data_gzip_b64 = base64gzip(templatefile("${path.module}/templates/user_data.sh.tpl", {
    app_py_b64      = base64encode(file("${path.module}/files/app.py"))
    config_json_b64 = base64encode(jsonencode(local.app_config))
  }))
}

resource "aws_launch_template" "this" {
  name                   = "${var.name}-lt"
  description            = "App ${var.app_version} build ${var.build_ref}"
  image_id               = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  update_default_version = true
  user_data              = local.user_data_gzip_b64

  iam_instance_profile {
    name = var.instance_profile_name
  }

  # Monitoreo detallado: métricas EC2 cada 60 s en lugar de 300 s.
  monitoring {
    enabled = true
  }

  # IMDSv2 obligatorio (metadatos solo con token de sesión).
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  network_interfaces {
    associate_public_ip_address = false
    delete_on_termination       = true
    security_groups             = [aws_security_group.web.id]
  }

  block_device_mappings {
    device_name = "/dev/sda1"

    ebs {
      volume_size           = 8
      volume_type           = "gp3"
      encrypted             = true
      delete_on_termination = true
    }
  }

  tag_specifications {
    resource_type = "instance"
    tags          = { Name = "${var.name}-web" }
  }

  tag_specifications {
    resource_type = "volume"
    tags          = { Name = "${var.name}-web" }
  }

  tags = { Name = "${var.name}-lt" }
}

resource "aws_autoscaling_group" "this" {
  count = var.habilitar_asg ? 1 : 0

  name                = var.asg_name
  vpc_zone_identifier = var.subnet_ids
  target_group_arns   = [aws_lb_target_group.this.arn]

  min_size         = var.min_capacity
  max_size         = var.max_capacity
  desired_capacity = var.min_capacity

  # Remediación: si el ALB marca la instancia como unhealthy, el ASG la reemplaza.
  health_check_type         = "ELB"
  health_check_grace_period = var.health_check_grace_period
  default_instance_warmup   = var.instance_warmup

  # Terraform espera a que las instancias estén sanas en el Target Group.
  wait_for_capacity_timeout = "15m"
  min_elb_capacity          = var.min_capacity

  # Métricas de grupo (capacidad deseada, en servicio, pendientes...) para el dashboard.
  metrics_granularity = "1Minute"
  enabled_metrics = [
    "GroupMinSize",
    "GroupMaxSize",
    "GroupDesiredCapacity",
    "GroupInServiceInstances",
    "GroupPendingInstances",
    "GroupTerminatingInstances",
    "GroupTotalInstances",
  ]

  # $Latest: cada instancia nueva usa la última versión del Launch Template.
  # No hay bloque instance_refresh: el SCP de AWS Academy deniega
  # autoscaling:StartInstanceRefresh. Un cambio de versión solo llega a las
  # instancias que se lancen después (escalado o reemplazo).
  launch_template {
    id      = aws_launch_template.this.id
    version = "$Latest"
  }

  tag {
    key                 = "Name"
    value               = "${var.name}-web"
    propagate_at_launch = true
  }

  lifecycle {
    # La política de escalado administra desired_capacity; un apply posterior
    # no debe devolverla al valor inicial.
    ignore_changes = [desired_capacity]
  }
}

# Target tracking: mantiene la CPU promedio del grupo cerca de cpu_target.
# AWS crea y administra sus dos alarmas (AlarmHigh / AlarmLow).
resource "aws_autoscaling_policy" "cpu" {
  count = var.habilitar_asg ? 1 : 0

  name                   = "${var.name}-cpu-target"
  autoscaling_group_name = aws_autoscaling_group.this[0].name
  policy_type            = "TargetTrackingScaling"

  target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ASGAverageCPUUtilization"
    }
    target_value     = var.cpu_target
    disable_scale_in = false
  }
}
