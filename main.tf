module "network" {
  source = "./modules/network"

  name               = local.name
  vpc_cidr           = var.vpc_cidr
  subnet_cidrs       = local.subnet_cidrs
  availability_zones = var.availability_zones
}

module "app" {
  source = "./modules/app"

  name                      = local.name
  aws_region                = var.aws_region
  vpc_id                    = module.network.vpc_id
  subnet_ids                = module.network.public_subnet_ids
  allowed_cidr              = var.allowed_cidr
  instance_type             = var.instance_type
  instance_profile_name     = var.instance_profile_name
  habilitar_asg             = var.habilitar_asg
  asg_name                  = local.asg_name
  min_capacity              = var.min_capacity
  max_capacity              = var.max_capacity
  cpu_target                = var.cpu_target
  health_check_grace_period = var.health_check_grace_period
  instance_warmup           = var.instance_warmup
  max_load_seconds          = var.max_load_seconds
  max_workers               = var.max_workers
  app_version               = var.app_version
  build_ref                 = var.build_ref
}
