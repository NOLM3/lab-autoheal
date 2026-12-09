#!/usr/bin/env bash
# Revisión previa a desplegar o ensayar: cuenta, sesión e inventario EC2/ASG en
# las dos regiones del Learner Lab. Cuenta TODAS las EC2 no terminadas.
# Uso: scripts/preflight.sh [limite=6]
set -euo pipefail

LIMIT="${1:-6}"
REGIONS=(us-east-1 us-west-2)
TOTAL=0

# Confirma que las credenciales del laboratorio están vigentes (enmascara la cuenta)
ARN=$(aws sts get-caller-identity --query Arn --output text)
echo "Identidad: $(sed -E 's/[0-9]{12}/************/' <<<"$ARN")"
echo "Hora UTC:  $(date -u +%FT%TZ)"

for R in "${REGIONS[@]}"; do
  echo "== $R"
  # Lista EC2 en cualquier estado salvo terminated (pending, running, stopping, stopped, shutting-down)
  aws ec2 describe-instances --region "$R" \
    --filters Name=instance-state-name,Values=pending,running,stopping,stopped,shutting-down \
    --query 'Reservations[].Instances[].[InstanceId,State.Name,InstanceType,Tags[?Key==`Name`]|[0].Value]' \
    --output text | sed 's/^/  EC2 /'
  # Cuenta esas EC2 para el total entre regiones
  N=$(aws ec2 describe-instances --region "$R" \
    --filters Name=instance-state-name,Values=pending,running,stopping,stopped,shutting-down \
    --query 'length(Reservations[].Instances[])' --output text)
  TOTAL=$((TOTAL + N))
  # Muestra los ASG con su capacidad deseada (otro ASG activo bloquea el ensayo)
  aws autoscaling describe-auto-scaling-groups --region "$R" \
    --query 'AutoScalingGroups[].[AutoScalingGroupName,DesiredCapacity,MinSize,MaxSize]' \
    --output text | sed 's/^/  ASG /'
done

echo "== EC2 no terminadas en total: $TOTAL (límite $LIMIT)"
if (( TOTAL > LIMIT )); then
  echo "ALTO: el inventario supera el límite." >&2
  exit 2
fi
