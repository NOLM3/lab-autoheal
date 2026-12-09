#!/usr/bin/env bash
# Copia las credenciales temporales del Learner Lab (perfil default de
# ~/.aws/credentials) a los secretos del repo GitHub, sin mostrarlas.
# Ejecutar al comienzo de cada sesión del laboratorio.
set -euo pipefail

REPO="${1:-$(gh repo view --json nameWithOwner -q .nameWithOwner)}"

for KEY in aws_access_key_id aws_secret_access_key aws_session_token; do
  VAL=$(aws configure get "$KEY")
  [[ -n "$VAL" ]] || { echo "Falta $KEY en ~/.aws/credentials" >&2; exit 1; }
  # Guarda el valor como secreto cifrado del repositorio (se lee por stdin, no por argumento)
  gh secret set "${KEY^^}" --repo "$REPO" <<<"$VAL"
done
echo "Secretos actualizados en $REPO: AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY, AWS_SESSION_TOKEN"
