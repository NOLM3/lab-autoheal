locals {
  name = var.project

  common_tags = {
    proyecto   = var.project
    entorno    = "learner-lab"
    gestionado = "terraform"
  }

  # Subredes públicas 10.X.10.0/24 y 10.X.20.0/24 dentro de la VPC /16.
  subnet_cidrs = [
    cidrsubnet(var.vpc_cidr, 8, 10),
    cidrsubnet(var.vpc_cidr, 8, 20),
  ]

  # Nombre estable del ASG: se pasa a la app sin crear un ciclo de dependencias.
  asg_name = "${var.project}-asg"
}
