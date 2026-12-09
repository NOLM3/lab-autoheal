variable "name" {
  description = "Prefijo de nombres."
  type        = string
}

variable "aws_region" {
  description = "Región, usada por el dashboard."
  type        = string
}

variable "vpc_id" {
  description = "VPC donde se despliega la app."
  type        = string
}

variable "subnet_ids" {
  description = "Subredes (dos zonas) para ALB y ASG."
  type        = list(string)
}

variable "allowed_cidr" {
  description = "Único origen autorizado hacia el ALB."
  type        = string
}

variable "instance_type" {
  description = "Tipo de instancia."
  type        = string
}

variable "instance_profile_name" {
  description = "Perfil de instancia existente (LabInstanceProfile)."
  type        = string
}

variable "habilitar_asg" {
  description = "Crea el ASG y su política cuando es true."
  type        = bool
}

variable "asg_name" {
  description = "Nombre estable del ASG."
  type        = string
}

variable "min_capacity" {
  description = "Capacidad mínima y deseada inicial."
  type        = number
}

variable "max_capacity" {
  description = "Capacidad máxima."
  type        = number
}

variable "cpu_target" {
  description = "Objetivo de CPU promedio (%)."
  type        = number
}

variable "health_check_grace_period" {
  description = "Gracia de salud del ASG (s)."
  type        = number
}

variable "instance_warmup" {
  description = "Calentamiento de instancia por defecto (s)."
  type        = number
}

variable "max_load_seconds" {
  description = "Duración máxima de carga CPU en la app (s)."
  type        = number
}

variable "max_workers" {
  description = "Procesos de carga máximos."
  type        = number
}

variable "app_version" {
  description = "Versión de la app."
  type        = string
}

variable "build_ref" {
  description = "Commit desplegado."
  type        = string
}
