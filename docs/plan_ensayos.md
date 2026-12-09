# Plan de ensayos — lab-autoheal

Se declara antes de ejecutar y no se ajusta después para convertir un fallo en éxito.

## Capacidad y límite de la cuenta

| Parámetro | Valor | Justificación |
|---|---|---|
| Capacidad inicial = mínima | 2 | Una instancia por zona; tolera la pérdida de una. |
| Máxima | 4 | Margen de +2 sobre la base para observar el escalado. |
| Reserva de reemplazo | 2 | Reemplazos o rebalanceos pueden superar temporalmente el máximo. |
| Límite de la cuenta | 6 EC2 | 4 + 2 = 6. Ninguna otra EC2 puede estar activa (`scripts/preflight.sh`). |

## Señales y decisiones

| Señal | Fuente / unidad / dimensión | Agregación / periodo | Condición | Decisión | Tipo |
|---|---|---|---|---|---|
| Demanda | `AWS/EC2 CPUUtilization` (%), `AutoScalingGroupName` | Promedio, 60 s (monitoreo detallado) | Objetivo 25 %: AlarmHigh con 3 de 3 puntos sobre 25; AlarmLow con 15 de 15 puntos bajo ~22,5 | Política target tracking: aumenta o reduce la capacidad deseada | Acción automática |
| Salud | Health check del TG en `/health` | Cada 10 s, timeout 5 s | 2 fallos seguidos → `unhealthy` | El ASG (con `health_check_type=ELB`) marca la instancia como Unhealthy, la termina y lanza otra | Acción automática |
| Salud (panel) | `AWS/ApplicationELB UnHealthyHostCount` | Máximo, 60 s | > 0 | Alarma sin acción, visible en el dashboard | Informativa |
| Errores | `HTTPCode_Target_5XX_Count` | Suma, 60 s | > 0 | Alarma sin acción | Informativa |
| Función | `GET /api/check` por el ALB, desde el PC | Cada 2 s, timeout 5 s | HTTP 200, `functional:true`, versión y build esperados | Aceptación del ensayo | Comprobación |

Si no hay datos, la alarma pasa a `INSUFFICIENT_DATA`: no se interpreta como cero ni como salud.

## Ensayo 1 — Demanda

- **Base (2 minutos):** 2 instancias `InService`/`healthy`, `/api/check` en 200 y ningún otro ensayo en curso.
- **Generador:** `POST /api/load` con `seconds=480`, `workers=2` en **una** instancia. Una t3.micro tiene 2 vCPU, así que esa instancia llega a ~100 % y el promedio del grupo de 2 queda en ~50 %, el doble del objetivo de 25 %.
- **Se espera al subir:**
  - AlarmHigh pasa a ALARM entre ~3 y 4 minutos después de iniciar la carga.
  - La actividad del ASG lanza instancias. La capacidad deseada es aproximadamente ⌈2 × 50 / 25⌉ = 4 (techo del máximo).
  - Las instancias nuevas quedan `healthy` en el TG y responden en `/api/check` con IDs nuevos.
- **Se espera al bajar:**
  - La carga termina por temporizador (o con Detener) y la CPU cae.
  - AlarmLow pasa a ALARM tras unos 15 minutos.
  - La capacidad vuelve a 2, sin bajar del mínimo.
- **Ventana total:** unos 35 minutos (2 de base, 8 de carga, unos 20 de reducción y 5 de estabilidad).
- **No se hace:** `set-desired-capacity`, ni lanzar o terminar instancias a mano.
- **Detención:** sesión del laboratorio con menos de 60 minutos restantes, más de 6 EC2, o falta de datos del observador.

## Ensayo 2 — Falla y remediación

- **Base:** 2 instancias `healthy`. La instancia objetivo lleva más de 180 s (la gracia) desde que pasó a `InService`, según la actividad del ASG.
- **Inyección:** `POST /api/fault` con `confirm = "FALLA <id>"` en la instancia que responde, identificada por la cabecera `X-Instance-Id`. El marcador es persistente, así que `/health` y `/api/check` devuelven 503 aunque se reinicie el proceso.
- **Detección:** el TG la marca `unhealthy` en unos 20 s (2 × 10 s).
- **Acción:** el ASG registra "ELB system health check failure", termina la instancia y lanza un reemplazo.
- **Recuperación esperada:** menos de 6 minutos. Incluye arranque, bootstrap y 2 health checks.
- **Aceptación:**
  - El ID nuevo es distinto del original, está `healthy` y responde `/api/check` con 200.
  - La capacidad vuelve a 2.
- **Degradación tolerada:** mientras la instancia falla se aceptan 503 aislados hasta que el ALB la saca. El resto de las peticiones las atiende la otra instancia.
- **Contingencia:** si a los 15 minutos no hay reemplazo, se registra la hora y se hace `terraform destroy`. Nunca se reparará a mano para presentarlo como automático.

## Registro

- `logs/http_<ensayo>_<utc>.csv`: generado por `scripts/observe_http.sh` cada 2 s.
- `logs/asg_<ensayo>_<utc>.log`: generado por `scripts/observe_asg.sh` cada 20 s.
- Ambos corren en el PC del operador, independiente de las instancias afectadas.
- Las muestras de CloudWatch se obtienen con `aws cloudwatch get-metric-statistics` al cerrar cada ensayo.
