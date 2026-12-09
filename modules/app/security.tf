resource "aws_security_group" "alb" {
  name        = "${var.name}-alb-sg"
  description = "ALB: HTTP solo desde el origen autorizado"
  vpc_id      = var.vpc_id

  tags = { Name = "${var.name}-alb-sg" }
}

resource "aws_security_group" "web" {
  name        = "${var.name}-web-sg"
  description = "EC2: HTTP solo desde el ALB; sin salida a Internet"
  vpc_id      = var.vpc_id

  tags = { Name = "${var.name}-web-sg" }
}

resource "aws_vpc_security_group_ingress_rule" "alb_http" {
  security_group_id = aws_security_group.alb.id
  description       = "HTTP desde la IP del operador"
  cidr_ipv4         = var.allowed_cidr
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
}

resource "aws_vpc_security_group_egress_rule" "alb_to_web" {
  security_group_id            = aws_security_group.alb.id
  description                  = "HTTP hacia las instancias"
  referenced_security_group_id = aws_security_group.web.id
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
}

resource "aws_vpc_security_group_ingress_rule" "web_from_alb" {
  #checkov:skip=CKV_AWS_260:Falso positivo: el origen es el SG del ALB, no 0.0.0.0/0.
  security_group_id            = aws_security_group.web.id
  description                  = "HTTP desde el ALB (trafico y health checks)"
  referenced_security_group_id = aws_security_group.alb.id
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
}

# Sin reglas de salida en el SG web: las respuestas al ALB se permiten por estado
# (los SG son stateful) y IMDS es link-local, no filtrado por SG.
