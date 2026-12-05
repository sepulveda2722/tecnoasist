#!/usr/bin/env bash
# Avisa (abre un Issue) cuando RustDesk publica una version mas nueva que la base de TecnoAsist.
# Uso: GH_TOKEN=... [DRY_RUN=1] [REPO=owner/repo] .github/scripts/check-upstream.sh
set -euo pipefail
UPSTREAM="rustdesk/rustdesk"
base=$(tr -d '[:space:]' < .tecnoasist-base-version)
latest=$(gh release view --repo "$UPSTREAM" --json tagName --jq .tagName)
echo "Base TecnoAsist: $base | Ultima de RustDesk: $latest"

newest=$(printf '%s\n%s\n' "$base" "$latest" | sort -V | tail -1)
if [ "$latest" = "$base" ] || [ "$newest" != "$latest" ]; then
  echo "Al dia: no hay version nueva."; exit 0
fi

title="Nueva version de RustDesk: $latest (base actual $base)"
if [ -n "${REPO:-}" ] && [ -z "${DRY_RUN:-}" ]; then
  if [ -n "$(gh issue list --repo "$REPO" --state open --search "\"$title\" in:title" --json number --jq '.[0].number // empty')" ]; then
    echo "Ya existe un aviso abierto para $latest."; exit 0
  fi
fi

# Avisos de seguridad publicados por RustDesk despues de la version base (informativo)
since=$(gh release view "$base" --repo "$UPSTREAM" --json publishedAt --jq .publishedAt 2>/dev/null || echo "1970-01-01T00:00:00Z")
adv=$(gh api "repos/$UPSTREAM/security-advisories?state=published&per_page=30" \
  --jq "[.[] | select(.published_at > \"$since\")] | map(\"- [\(.ghsa_id)](\(.html_url)) (\(.severity)): \(.summary)\") | join(\"\n\")" 2>/dev/null || true)
[ -z "$adv" ] && adv="_Ninguno publicado desde la version base (o no se pudo consultar)._"

body=$(cat <<MD
RustDesk publico **$latest**. TecnoAsist esta basado en **$base**.

- Notas de la version: https://github.com/$UPSTREAM/releases/tag/$latest
- Cambios: https://github.com/$UPSTREAM/compare/$base...$latest

### Avisos de seguridad de RustDesk desde $base
$adv

### Que hacer
1. Leer las notas. Si hay correcciones de seguridad, priorizar.
2. Seguir **"Actualizar a una version nueva de RustDesk"** en \`TECNOASIST.md\`.
3. **Verificar** que \`RENDEZVOUS_SERVERS\` y \`RS_PUB_KEY\` siguen siendo los de TecnoAsist (la compilacion lo comprueba sola).
4. Probar en un equipo antes de entregarlo a clientes.
5. Al terminar, actualizar \`.tecnoasist-base-version\` a $latest y **cerrar este aviso a mano** (si no, el siguiente chequeo no lo repite pero tampoco lo cierra).

_Aviso generado automaticamente por \`.github/workflows/tecnoasist-upstream-check.yml\`._
MD
)

if [ -n "${DRY_RUN:-}" ]; then
  echo "--- DRY_RUN: se abriria este Issue ---"; echo "TITULO: $title"; echo "$body"; exit 0
fi
gh issue create --repo "${REPO:?falta REPO}" --title "$title" --body "$body"
