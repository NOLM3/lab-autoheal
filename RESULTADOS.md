# Resultados — lab-autoheal (2026-12-09)

La ejecución real se hizo en AWS Academy Learner Lab, región us-east-1. Toda la infraestructura se creó y se destruyó con Terraform desde GitHub Actions. Cada afirmación de este documento remite a un registro de [`evidencias/`](evidencias/) o a una ejecución del pipeline.

| Ensayo | Resultado | Tiempo clave |
|---|---|---|
| Demanda (autoescalamiento) | 2 → 4 → 2 instancias, solo por la política target tracking | +3 min 29 s de la carga a la decisión de escalar |
| Falla (autorremediación) | El ASG reemplazó la instancia con 503 por salud ELB, sin intervención manual | **3 min 11 s** de la falla a un reemplazo que responde HTTP 200 |
| Limpieza | `terraform destroy`: 22 recursos destruidos; inventario 0 en ambas regiones | — |

Duración total: 1 h 17 min desde el plan hasta la limpieza verificada, de las cuales 57 min fueron en AWS ([`cronometro.txt`](evidencias/cronometro.txt)).

## Cómo verificarlo

| Fuente | Qué demuestra |
|---|---|
| [`evidencias/cloudwatch/asg_actividades.tsv`](evidencias/cloudwatch/asg_actividades.tsv) | Las actividades del ASG con la causa que escribió AWS: qué alarma disparó la política y la frase *"ELB system health check failure"* |
| [`evidencias/cloudwatch/cw_*.tsv`](evidencias/cloudwatch/) | Las métricas de CloudWatch por minuto: CPU del grupo, capacidad deseada y en servicio, y destinos sanos y enfermos. Las horas están en UTC−3 (hora local de Chile) |
| [`evidencias/demanda/http_*.csv`](evidencias/demanda/), [`evidencias/falla/http_*.csv`](evidencias/falla/) | Cada petición a `/api/check`, cada 2 s, desde un observador externo a AWS: hora UTC, código HTTP, error de curl, latencia e instancia que respondió |
| [`evidencias/*/asg_*.log`](evidencias/) | Una instantánea cada 10–20 s de la capacidad, la salud de los destinos y las alarmas de la política |
| [`evidencias/bitacora.txt`](evidencias/bitacora.txt) | La línea de tiempo del operador, incluidos los incidentes. Las IPs públicas están enmascaradas |
| [GitHub Actions](https://github.com/NOLM3/lab-autoheal/actions) | Controles, plan, apply y destroy (tabla al final) |

## Ensayo 1 — Demanda y autoescalamiento

Se ejecutó `POST /api/load` (480 s, 2 procesos) en **una** instancia, `i-01f9c76428205719a`. Con 2 instancias, el promedio del grupo pasa de ~0 % a ~50 %, el doble del objetivo de 25 %.

```mermaid
xychart-beta
  title "CPU promedio del ASG (%) — objetivo 25 %"
  x-axis "Minuto (18:xx UTC)" 22 --> 58
  y-axis "CPU %" 0 --> 60
  line [0.2,0.2,0.2,40.1,50.1,50.1,50.1,50.1,25.2,25.2,25.1,5.3,0.2,0.2,0.2,0.2,0.2,0.2,0.2,0.2,0.2,0.2,0.2,0.2,0.2,0.2,0.2,0.2,0.2,0.2,0.2,0.2,0.2,0.3,0.2,0.2,0.2]
```

```mermaid
xychart-beta
  title "Capacidad deseada del ASG (instancias)"
  x-axis "Minuto (18:xx UTC)" 22 --> 58
  y-axis "Instancias" 0 --> 5
  line [2,2,2,2,2,2,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,3,2,2,2,2,2,2,2,2,2]
```

| Hora UTC | Evento | Fuente |
|---|---|---|
| 18:24:50 | Comienza la carga en `i-01f9c76428205719a` | bitácora, respuesta 202 |
| 18:25–18:29 | La CPU del grupo sube de 40,1 % a 50,1 % | `cw_cpu_asg.tsv` |
| 18:28:19 | `AlarmHigh` pasa a ALARM y la política cambia la capacidad de 2 a 4 | `asg_actividades.tsv` |
| 18:28:29 | Se lanzan `i-0396ce5482addd4aa` e `i-0ce8aa616ba1412a4` | `asg_actividades.tsv` |
| 18:29:52 | Las instancias nuevas responden HTTP 200 por el ALB | `http_demanda_*.csv` |
| 18:30–18:32 | La misma carga repartida entre 4 instancias da un promedio de 25,2 %, el objetivo, por eso no escala más | `cw_cpu_asg.tsv` |
| 18:32:50 | La carga termina por el temporizador del servidor | bitácora |
| 18:48:50 | `AlarmLow` (15 min bajo el umbral) baja la capacidad de 4 a 3 | `asg_actividades.tsv` |
| 18:50:17 | Baja de 3 a 2 (el mínimo). Queda una instancia por zona | `asg_actividades.tsv` |

**Lo que no se hizo:** no se usó `set-desired-capacity` ni se lanzaron o terminaron instancias a mano.

## Ensayo 2 — Falla y remediación automática

Se ejecutó `POST /api/fault` en `i-0ce8aa616ba1412a4`. La instancia deja un marcador persistente y, desde ese momento, `/health` y `/api/check` devuelven 503 aunque el proceso se reinicie. La app no repara nada por sí misma.

```mermaid
xychart-beta
  title "Destinos sanos en el Target Group (máximo por minuto)"
  x-axis "Minuto (18:xx UTC)" 22 --> 58
  y-axis "Destinos healthy" 0 --> 5
  line [2,2,2,2,2,2,2,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,4,3,2,2,2,2,1,1,1,2,2]
```

| Hora UTC | Δ desde la falla | Evento | Fuente |
|---|---|---|---|
| 18:54:20.402 | 0 s | Se inyecta la falla en `i-0ce8aa616ba1412a4` | respuesta del POST |
| 18:54:22 – 18:54:39 | +2 a +19 s | 5 respuestas 503 de esa instancia; la otra sigue respondiendo 200 | `http_falla_*.csv` |
| ≈18:54:40 | ≈ +20 s | El Target Group la marca `unhealthy` y deja de enviarle tráfico | `asg_falla_*.log` |
| 18:56:10 | +110 s | El ASG registra *"an instance was taken out of service in response to an ELB system health check failure"* y lanza `i-0250f9f4ff4664556` | `asg_actividades.tsv` |
| 18:57:26 | +3 min 6 s | La instancia con falla queda terminada | `asg_actividades.tsv` |
| 18:57:31 | **+3 min 11 s** | El reemplazo responde 200 con `functional: true`, la versión 1.0.0 y el build `73c15d1` | `http_falla_*.csv` |

**Impacto observado:** 5 peticiones fallidas, todas en los primeros ~20 s.

## Verificación final

- **Plan posterior con el mismo código:** *"No changes. Your infrastructure matches the configuration."* La capacidad que cambió la política no genera diferencias, porque `desired_capacity` está en `ignore_changes`.
- **Estado final antes de destruir:** 2 instancias `healthy`, una por zona (`i-01f9c76428205719a` original e `i-0250f9f4ff4664556` reemplazo). Ambas responden 200 con la versión y el build esperados.

## Incidentes (se conservan, no se ocultan)

1. **La IP pública del operador cambió durante el ensayo de demanda** (de `x.x.x.231` a `x.x.x.190`).
   - El SG del ALB solo admitía la IP anterior, así que el observador HTTP registró timeouts entre las 18:33:31 y las 18:47 UTC.
   - Hubo además un corte breve de Internet hacia las 18:44.
   - La infraestructura no se vio afectada: CloudWatch y las actividades del ASG cubren ese tramo.
   - Se corrigió con un apply que solo cambió la regla del SG (0 creados, 1 cambiado, 0 destruidos).
2. **Instance Refresh está bloqueado por un SCP de AWS Academy.** El diseño no lo usa: el ASG lanza con `$Latest` y la remediación es por reemplazo.
3. **GitHub Free no permite revisores obligatorios en repos privados.** El gate de despliegue es un `workflow_dispatch` manual con la confirmación `APLICAR` o `DESTRUIR`. Un push nunca aplica cambios.

## Ejecuciones del pipeline

| Paso | Ejecución | Resultado |
|---|---|---|
| Primer push: controles | [48369202441](https://github.com/NOLM3/lab-autoheal/actions/runs/48369202441) | Controles en verde. El plan falla a propósito: aún no había credenciales |
| Etapa 1: red, ALB y TG | [48370220359](https://github.com/NOLM3/lab-autoheal/actions/runs/48370220359) | Apply correcto. El paso de verificación falló por un bug, corregido en la PR #1 |
| PR #1: etapa 2 | [48371335664](https://github.com/NOLM3/lab-autoheal/actions/runs/48371335664) | Controles y plan: 2 recursos a crear, 1 a cambiar |
| Etapa 2: ASG y política | [48371785305](https://github.com/NOLM3/lab-autoheal/actions/runs/48371785305) | Apply correcto: 2 instancias `healthy` |
| Corrección de la IP autorizada | [48377680699](https://github.com/NOLM3/lab-autoheal/actions/runs/48377680699) | 0 creados, 1 cambiado, 0 destruidos |
| Plan de verificación final | [48380193749](https://github.com/NOLM3/lab-autoheal/actions/runs/48380193749) | *No changes* |
| Destroy | [48380649933](https://github.com/NOLM3/lab-autoheal/actions/runs/48380649933) | 22 destruidos; estado vacío |
