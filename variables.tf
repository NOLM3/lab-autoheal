variable "project" {
  description = "Nombre del proyecto; prefijo de todos los recursos."
  type        = string
  default     = "lab-autoheal"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{2,20}$", var.project))
    error_message = "project: minúsculas, dígitos y guiones, 3 a 21 caracteres."
  }
}

variable "aws_region" {
  description = "Región del despliegue (Learner Lab admite us-east-1 y us-west-2)."
  type        = string
  default     = "us-east-1"

  validation {
    condition     = contains(["us-east-1", "us-west-2"], var.aws_region)
    error_message = "aws_region debe ser us-east-1 o us-west-2."
  }
}

variable "availability_zones" {
  description = "Dos zonas de disponibilidad distintas para las subredes del ALB."
  type        = list(string)
  default     = ["us-east-1a", "us-east-1b"]

  validation {
    condition     = length(var.availability_zones) == 2 && length(distinct(var.availability_zones)) == 2
    error_message = "Se requieren exactamente dos zonas distintas."
  }
}

variable "vpc_cidr" {
  description = "Rango de la VPC."
  type        = string
  default     = "10.6.0.0/16"

  validation {
    condition     = can(cidrhost(var.vpc_cidr, 0)) && endswith(var.vpc_cidr, "/16")
    error_message = "vpc_cidr debe ser un CIDR /16 válido."
  }
}

variable "allowed_cidr" {
  description = "Único origen autorizado a llegar al ALB (IP pública del operador /32)."
  type        = string

  validation {
    condition     = can(cidrhost(var.allowed_cidr, 0)) && var.allowed_cidr != "0.0.0.0/0"
    error_message = "allowed_cidr debe ser un CIDR válido y distinto de 0.0.0.0/0."
  }
}

variable "instance_type" {
  description = "Tipo de instancia EC2 (2 vCPU en t3.micro)."
  type        = string
  default     = "t3.micro"

  validation {
    condition     = contains(["t3.micro", "t3.small"], var.instance_type)
    error_message = "Solo se admiten t3.micro o t3.small."
  }
}

variable "instance_profile_name" {
  description = "Perfil de instancia existente del Learner Lab (no se crea IAM)."
  type        = string
  default     = "LabInstanceProfile"
}

variable "habilitar_asg" {
  description = "Etapa de despliegue: false crea red/ALB/TG; true crea además el ASG."
  type        = bool
  default     = false
}

variable "min_capacity" {
  description = "Capacidad mínima (y deseada inicial) del ASG."
  type        = number
  default     = 2

  validation {
    condition     = var.min_capacity >= 1
    error_message = "min_capacity debe ser al menos 1."
  }
}

variable "max_capacity" {
  description = "Capacidad máxima del ASG."
  type        = number
  default     = 4

  validation {
    condition     = var.max_capacity > var.min_capacity
    error_message = "max_capacity debe ser mayor que min_capacity para poder escalar."
  }

  validation {
    condition     = var.max_capacity + var.replacement_reserve <= var.instance_limit
    error_message = "max_capacity + replacement_reserve supera el límite de EC2 de la cuenta."
  }
}

variable "replacement_reserve" {
  description = "Posiciones EC2 reservadas para reemplazos temporales fuera del máximo del grupo."
  type        = number
  default     = 2

  validation {
    condition     = var.replacement_reserve >= 1 && var.replacement_reserve <= 3
    error_message = "replacement_reserve debe estar entre 1 y 3."
  }
}

variable "instance_limit" {
  description = "Máximo de EC2 simultáneas permitido en la cuenta (regla del laboratorio)."
  type        = number
  default     = 6
}

variable "cpu_target" {
  description = "Objetivo de CPU promedio del grupo (%) para la política target tracking."
  type        = number
  default     = 25

  validation {
    condition     = var.cpu_target >= 10 && var.cpu_target <= 80
    error_message = "cpu_target debe estar entre 10 y 80."
  }
}

variable "health_check_grace_period" {
  description = "Segundos en que el ASG ignora la salud de una instancia recién lanzada."
  type        = number
  default     = 180
}

variable "instance_warmup" {
  description = "Segundos en que una instancia nueva no aporta a la métrica de la política."
  type        = number
  default     = 120
}

variable "max_load_seconds" {
  description = "Duración máxima de una activación de carga CPU en la app."
  type        = number
  default     = 480

  validation {
    condition     = var.max_load_seconds >= 5 && var.max_load_seconds <= 600
    error_message = "max_load_seconds debe estar entre 5 y 600."
  }
}

variable "max_workers" {
  description = "Procesos de carga CPU máximos por activación."
  type        = number
  default     = 2

  validation {
    condition     = var.max_workers >= 1 && var.max_workers <= 2
    error_message = "max_workers debe ser 1 o 2."
  }
}

variable "app_version" {
  description = "Versión funcional de la app desplegada."
  type        = string
  default     = "1.0.0"
}

variable "build_ref" {
  description = "Commit que generó el despliegue (lo entrega el pipeline)."
  type        = string
  default     = "local"
}
