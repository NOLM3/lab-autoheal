# Pruebas sin AWS real: mock_provider devuelve valores falsos y no crea recursos.

mock_provider "aws" {
  mock_data "aws_ami" {
    defaults = {
      id = "ami-0123456789abcdef0"
    }
  }

  mock_resource "aws_lb" {
    defaults = {
      arn        = "arn:aws:elasticloadbalancing:us-east-1:123456789012:loadbalancer/app/lab-autoheal-alb/0123456789abcdef"
      arn_suffix = "app/lab-autoheal-alb/0123456789abcdef"
      dns_name   = "lab-autoheal-alb-123.us-east-1.elb.amazonaws.com"
    }
  }

  mock_resource "aws_lb_target_group" {
    defaults = {
      arn        = "arn:aws:elasticloadbalancing:us-east-1:123456789012:targetgroup/lab-autoheal-tg/0123456789abcdef"
      arn_suffix = "targetgroup/lab-autoheal-tg/0123456789abcdef"
    }
  }

  mock_resource "aws_launch_template" {
    defaults = {
      id             = "lt-0123456789abcdef0"
      latest_version = 1
    }
  }

  mock_resource "aws_cloudwatch_metric_alarm" {
    defaults = {
      arn = "arn:aws:cloudwatch:us-east-1:123456789012:alarm:mock"
    }
  }
}

variables {
  allowed_cidr = "203.0.113.10/32"
  build_ref    = "test"
}

run "etapa1_red_y_alb_sin_asg" {
  command = apply

  variables {
    habilitar_asg = false
  }

  assert {
    condition     = output.asg_name == null
    error_message = "En la etapa 1 (habilitar_asg = false) no debe existir ASG."
  }

  assert {
    condition     = output.subnet_cidrs == ["10.6.10.0/24", "10.6.20.0/24"]
    error_message = "Las subredes deben ser 10.6.10.0/24 y 10.6.20.0/24."
  }

  assert {
    condition     = output.capacidad.maxima + output.capacidad.reserva <= output.capacidad.limite
    error_message = "max + reserva debe caber en el límite de 6 EC2."
  }

  assert {
    condition     = output.user_data_gzip_bytes < 16384
    error_message = "El user_data comprimido supera 16 KiB."
  }
}

run "etapa2_asg_con_salud_elb" {
  command = apply

  variables {
    habilitar_asg = true
  }

  assert {
    condition     = output.asg_name == "lab-autoheal-asg"
    error_message = "El ASG debe llamarse lab-autoheal-asg."
  }
}

# Pruebas directas del módulo app para revisar atributos internos.
run "modulo_app_configuracion_asg" {
  command = apply

  module {
    source = "./modules/app"
  }

  variables {
    name                      = "lab-autoheal"
    aws_region                = "us-east-1"
    vpc_id                    = "vpc-12345678"
    subnet_ids                = ["subnet-aaaa1111", "subnet-bbbb2222"]
    instance_type             = "t3.micro"
    instance_profile_name     = "LabInstanceProfile"
    habilitar_asg             = true
    asg_name                  = "lab-autoheal-asg"
    min_capacity              = 2
    max_capacity              = 4
    cpu_target                = 25
    health_check_grace_period = 180
    instance_warmup           = 120
    max_load_seconds          = 480
    max_workers               = 2
    app_version               = "1.0.0"
  }

  assert {
    condition     = aws_autoscaling_group.this[0].health_check_type == "ELB"
    error_message = "La remediación exige health_check_type = ELB."
  }

  assert {
    condition     = aws_autoscaling_group.this[0].min_size == 2 && aws_autoscaling_group.this[0].max_size == 4
    error_message = "Capacidad esperada 2..4."
  }

  assert {
    condition     = length(aws_autoscaling_group.this[0].instance_refresh) == 0
    error_message = "No debe haber instance_refresh (bloqueado por SCP)."
  }

  assert {
    condition     = aws_autoscaling_policy.cpu[0].target_tracking_configuration[0].target_value == 25
    error_message = "La política debe tener objetivo de CPU 25."
  }

  assert {
    condition     = aws_lb_target_group.this.health_check[0].path == "/health"
    error_message = "El health check debe usar /health."
  }

  assert {
    condition     = aws_launch_template.this.metadata_options[0].http_tokens == "required"
    error_message = "IMDSv2 debe ser obligatorio."
  }

  assert {
    condition     = aws_launch_template.this.network_interfaces[0].associate_public_ip_address == "false"
    error_message = "Las instancias no deben tener IP pública."
  }

  assert {
    condition     = aws_launch_template.this.iam_instance_profile[0].name == "LabInstanceProfile"
    error_message = "Debe usarse LabInstanceProfile."
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.unhealthy_hosts.actions_enabled == false
    error_message = "La alarma de destinos enfermos es solo informativa."
  }
}

run "rechaza_origen_abierto" {
  command = plan

  variables {
    allowed_cidr = "0.0.0.0/0"
  }

  expect_failures = [var.allowed_cidr]
}

run "rechaza_capacidad_sobre_limite" {
  command = plan

  variables {
    max_capacity        = 5
    replacement_reserve = 2
  }

  expect_failures = [var.max_capacity]
}

run "rechaza_region_no_soportada" {
  command = plan

  variables {
    aws_region = "sa-east-1"
  }

  expect_failures = [var.aws_region]
}
