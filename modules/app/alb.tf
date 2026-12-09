resource "aws_lb" "this" {
  #checkov:skip=CKV_AWS_91:Laboratorio efímero; sin bucket de logs de acceso para no dejar recursos extra.
  #checkov:skip=CKV_AWS_150:Se destruye al final de cada sesión; la protección de borrado impediría terraform destroy.
  #checkov:skip=CKV2_AWS_28:Sin WAF; el SG limita el origen a una sola IP /32.
  #checkov:skip=CKV2_AWS_76:Sin WAF; el SG limita el origen a una sola IP /32.
  #checkov:skip=CKV2_AWS_20:Sin certificado en Learner Lab: no hay HTTPS al que redirigir.
  name                       = "${var.name}-alb"
  internal                   = false
  load_balancer_type         = "application"
  security_groups            = [aws_security_group.alb.id]
  subnets                    = var.subnet_ids
  drop_invalid_header_fields = true
  idle_timeout               = 30

  tags = { Name = "${var.name}-alb" }
}

resource "aws_lb_target_group" "this" {
  #checkov:skip=CKV_AWS_378:Tráfico ALB→EC2 dentro de la VPC; sin certificado en las instancias.
  name                 = "${var.name}-tg"
  port                 = 80
  protocol             = "HTTP"
  target_type          = "instance"
  vpc_id               = var.vpc_id
  deregistration_delay = 30

  # 2 fallos x 10 s => una instancia con 503 pasa a unhealthy en ~20 s.
  health_check {
    path                = "/health"
    matcher             = "200"
    interval            = 10
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 2
  }

  # Afinidad por cookie: facilita que el navegador hable siempre con la misma
  # instancia. curl sin cookie sigue repartiéndose entre todas.
  stickiness {
    type            = "lb_cookie"
    cookie_duration = 600
    enabled         = true
  }

  tags = { Name = "${var.name}-tg" }
}

resource "aws_lb_listener" "http" {
  #checkov:skip=CKV_AWS_2:Sin dominio ni certificado en Learner Lab; tráfico HTTP restringido a una IP /32.
  #checkov:skip=CKV_AWS_103:Ver CKV_AWS_2: no hay listener TLS.
  #checkov:skip=CKV2_AWS_20:Ver CKV_AWS_2: no hay HTTPS al que redirigir.
  load_balancer_arn = aws_lb.this.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.this.arn
  }
}
