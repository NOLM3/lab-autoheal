#!/usr/bin/env bash
# Observador del controlador: cada INTERVAL segundos registra capacidad del ASG,
# instancias, salud en el Target Group, alarmas de la política y nuevas
# actividades de escalado. Uso: scripts/observe_asg.sh <tg_arn> <etiqueta> [intervalo=20]
set -uo pipefail

ASG="lab-autoheal-asg"
TG="${1:?ARN del target group}"
TAG="${2:?etiqueta del ensayo}"
INTERVAL="${3:-20}"
mkdir -p logs
OUT="logs/asg_${TAG}_$(date -u +%Y%m%dT%H%M%SZ).log"
SEEN=""
echo "Escribiendo $OUT (Ctrl+C para terminar)" >&2

while true; do
  {
    echo "=== $(date -u +%FT%TZ)"
    # Capacidad del grupo y estado de cada instancia según el ASG
    aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names "$ASG" \
      --query 'AutoScalingGroups[0].{deseada:DesiredCapacity,min:MinSize,max:MaxSize,instancias:Instances[].[InstanceId,AvailabilityZone,LifecycleState,HealthStatus]}' \
      --output json 2>&1
    # Salud de cada destino según el balanceador
    aws elbv2 describe-target-health --target-group-arn "$TG" \
      --query 'TargetHealthDescriptions[].[Target.Id,TargetHealth.State,TargetHealth.Reason]' --output text 2>&1
    # Estado de las alarmas que creó la política target tracking
    aws cloudwatch describe-alarms --alarm-name-prefix "TargetTracking-$ASG" \
      --query 'MetricAlarms[].[AlarmName,StateValue,StateUpdatedTimestamp]' --output text 2>&1
    # Actividades de escalado; solo se imprimen las no vistas antes
    ACTS=$(aws autoscaling describe-scaling-activities --auto-scaling-group-name "$ASG" --max-items 10 \
      --query 'Activities[].[ActivityId,StartTime,EndTime,StatusCode,Description,Cause]' --output text 2>&1)
    while IFS= read -r line; do
      id=${line%%$'\t'*}
      [[ -z "$id" || "$SEEN" == *"$id"* ]] && continue
      echo "ACTIVIDAD $line"
    done <<<"$ACTS"
  } >> "$OUT"
  SEEN=$(cut -f1 <<<"$ACTS" | tr '\n' ' ')$SEEN
  sleep "$INTERVAL"
done
