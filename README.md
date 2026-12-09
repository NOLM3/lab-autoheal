# lab-autoheal

Prueba de automatización en AWS Academy Learner Lab con Terraform y GitHub Actions. Incluye:

- monitoreo con CloudWatch;
- balanceo con ALB;
- autoescalamiento por CPU (target tracking);
- autorremediación: el ASG reemplaza instancias que fallan el health check del ALB.

**Resultados de la ejecución real (2026-12-09):** ver [RESULTADOS.md](RESULTADOS.md). Escalado 2 → 4 → 2 por CPU y autorremediación en 3 min 11 s, con evidencias en [`evidencias/`](evidencias/).

## Arquitectura

```mermaid
flowchart LR
  op[PC del operador<br/>observadores HTTP y ASG] -- HTTP solo IP /32 --> alb[ALB lab-autoheal-alb]
  alb --> tg[Target Group<br/>health /health c/10s]
  tg --> asg[ASG lab-autoheal-asg<br/>2..4 t3.micro, salud ELB]
  asg --> ec2a[EC2 us-east-1a<br/>app Python]
  asg --> ec2b[EC2 us-east-1b<br/>app Python]
  ec2a & ec2b -- CPUUtilization 60s --> cw[CloudWatch]
  cw -- AlarmHigh/AlarmLow --> pol[Política target tracking 25%]
  pol -- capacidad deseada --> asg
  tg -- unhealthy --> asg
  cw --> dash[Dashboard + alarmas informativas]
  gh[GitHub Actions<br/>controles, plan, apply] -- terraform --> aws[(AWS)]
  gh -- state --> s3[(S3 lab-autoheal-tfstate)]
```

- Las instancias usan **LabInstanceProfile**; no se crea IAM.
- Están en subredes públicas pero **sin IP pública** y sin salida a Internet. La app usa solo la biblioteca estándar de Python, que ya trae Ubuntu 24.04.

## Restricciones del entorno

- **Instance Refresh no se usa:** el SCP de AWS Academy deniega `autoscaling:StartInstanceRefresh`. El ASG lanza con `$Latest` del Launch Template, así que una versión nueva solo llega a las instancias que se lancen después.
- **Capacidad deseada:** `desired_capacity` está en `ignore_changes`. La administra la política de escalado, y un `apply` posterior no la revierte.
- **Sin TLS:** el ALB solo acepta la IP del operador.
- **Límite de 6 EC2 por cuenta:** máximo 4 + reserva 2.

## Pipeline y gate de aprobación

- **Automático:** PR y push a `main` ejecutan los controles y el plan.
  - Controles: `fmt`, `validate`, `terraform test`, TFLint y Checkov.
  - Plan: se publica en el resumen de la ejecución.
- **Manual:** `apply` y `destroy` corren solo con `workflow_dispatch`, escribiendo `APLICAR` o `DESTRUIR`. Nunca se aplican por un push.
- **Sin revisor:** GitHub Free no permite revisores obligatorios en repos privados. El environment `aprobacion` existe sin revisor y sirve como historial de despliegues.

## Uso

```bash
# Revisa cuenta, sesión e inventario antes de cualquier despliegue o ensayo
scripts/preflight.sh
# Copia las credenciales vigentes del laboratorio a los secretos del repo
scripts/sync_secrets.sh
# Lanza el apply autorizado desde el pipeline
gh workflow run terraform.yml -f accion=apply -f confirmar=APLICAR
```

**Despliegue en dos etapas:**
1. Con `habilitar_asg = false` se crean la red, el ALB y el TG.
2. Con `true` se crea el ASG y su política.

## Ensayos

Ver [docs/plan_ensayos.md](docs/plan_ensayos.md).

## Limpieza

```bash
# Destruye toda la infraestructura desde el pipeline
gh workflow run terraform.yml -f accion=destroy -f confirmar=DESTRUIR
```

Después se verifica con el CLI que no queden recursos `lab-autoheal` en us-east-1 ni en us-west-2. Luego se borra el bucket de estado.
