variable "name" {
  description = "Prefijo de nombres."
  type        = string
}

variable "vpc_cidr" {
  description = "CIDR de la VPC."
  type        = string
}

variable "subnet_cidrs" {
  description = "CIDR de las subredes públicas, una por zona."
  type        = list(string)
}

variable "availability_zones" {
  description = "Zonas de las subredes, en el mismo orden que subnet_cidrs."
  type        = list(string)
}
