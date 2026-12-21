#!/usr/bin/env bash
# Publica el siguiente carrusel de api/cola.txt en Instagram (@fincaenclaro).
# Credenciales: variables de entorno IG_USER_ID e IG_TOKEN, o un fichero api/.env (no versionado).
# Sin estado local: consulta Instagram para saber qué carruseles ya están publicados
# (cada pie de foto termina en "ref CX") y no publica dos veces el mismo día.
set -euo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_RAW="${REPO_RAW:-https://raw.githubusercontent.com/fincaenclaro/fincaenclaro-img/main}"
API="https://graph.facebook.com/v21.0"

[ -f "$DIR/.env" ] && { set -a; . "$DIR/.env"; set +a; }
if [ -z "${IG_USER_ID:-}" ] || [ -z "${IG_TOKEN:-}" ]; then
  echo "ERROR: faltan credenciales (IG_USER_ID / IG_TOKEN o api/.env). No se ha publicado nada."; exit 2
fi
[ -f "$DIR/cola.txt" ] || { echo "ERROR: no existe cola.txt"; exit 2; }
command -v jq >/dev/null || { echo "ERROR: falta jq"; exit 2; }

media=$(curl -sS -G "$API/$IG_USER_ID/media" --data-urlencode "fields=caption,timestamp" \
  --data-urlencode "limit=50" --data-urlencode "access_token=$IG_TOKEN")
echo "$media" | jq -e '.data' >/dev/null 2>&1 || { echo "ERROR leyendo publicaciones: $(echo "$media" | jq -r '.error.message // "respuesta invalida"')"; exit 3; }

hoy=$(date -u +%F)
if echo "$media" | jq -e --arg d "$hoy" '[.data[]|select((.caption//"")|test("ref C[0-9]+$"))|select(.timestamp|startswith($d))]|length>0' >/dev/null; then
  echo "Ya se publico un carrusel hoy ($hoy). No se publica otro."; exit 0
fi

next=""; caption=""
while IFS='|' read -r id cap; do
  [ -z "$id" ] && continue
  if ! echo "$media" | jq -e --arg r "ref $id" '[.data[]|select((.caption//"")|endswith($r))]|length>0' >/dev/null; then
    next="$id"; caption="$cap"; break
  fi
done < "$DIR/cola.txt"
[ -n "$next" ] || { echo "Cola vacia: ya se publicaron todos los carruseles."; exit 0; }

children=()
for n in 1 2 3 4; do
  r=$(curl -sS -X POST "$API/$IG_USER_ID/media" --data-urlencode "image_url=$REPO_RAW/${next}_${n}.jpg" \
      -d "is_carousel_item=true" --data-urlencode "access_token=$IG_TOKEN")
  cid=$(echo "$r" | jq -r '.id // empty'); [ -n "$cid" ] || { echo "ERROR subiendo ${next}_${n}: $(echo "$r" | jq -r '.error.message // .')"; exit 4; }
  children+=("$cid")
done
ids=$(IFS=,; echo "${children[*]}")
r=$(curl -sS -X POST "$API/$IG_USER_ID/media" -d "media_type=CAROUSEL" --data-urlencode "children=$ids" \
    --data-urlencode "caption=$caption · ref $next" --data-urlencode "access_token=$IG_TOKEN")
cont=$(echo "$r" | jq -r '.id // empty'); [ -n "$cont" ] || { echo "ERROR creando carrusel: $(echo "$r" | jq -r '.error.message // .')"; exit 4; }
sleep 5
r=$(curl -sS -X POST "$API/$IG_USER_ID/media_publish" -d "creation_id=$cont" --data-urlencode "access_token=$IG_TOKEN")
pub=$(echo "$r" | jq -r '.id // empty'); [ -n "$pub" ] || { echo "ERROR publicando: $(echo "$r" | jq -r '.error.message // .')"; exit 4; }
echo "Publicado carrusel $next. id=$pub"
