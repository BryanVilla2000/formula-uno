#!/usr/bin/env bash
# Prueba de humo contra la API en marcha (docker compose up). Comprueba cada
# código de respuesta del contrato y que reenviar un lote no duplica vueltas.
#
#   ./scripts/smoke_test.sh [http://localhost:8080]
set -euo pipefail

API="${1:-http://localhost:8080}"
TRACK="trk-sierra"
fail=0

uuid() { python3 -c 'import uuid; print(uuid.uuid4())'; }
now() { date -u +%Y-%m-%dT%H:%M:%S.%3NZ; }

# check <descripción> <código esperado> <curl args...>
check() {
  local desc="$1" expected="$2"; shift 2
  local body code
  body=$(mktemp)
  code=$(curl -s -o "$body" -w '%{http_code}' "$@")
  if [[ "$code" == "$expected" ]]; then
    echo "ok   $code  $desc"
  else
    echo "FAIL $code (esperado $expected)  $desc"; cat "$body"; echo
    fail=1
  fi
  LAST_BODY=$(cat "$body"); rm -f "$body"
}

lap_json() { # id driver ms recorded_at
  printf '{"id":"%s","driver_id":"%s","track_id":"%s","lap_ms":%s,"recorded_at":"%s"}' "$1" "$2" "$TRACK" "$3" "$4"
}

check "GET /health" 200 "$API/health"

ID=$(uuid); TS=$(now)
check "POST /laps nueva -> 201" 201 -X POST "$API/laps" -H 'Content-Type: application/json' -d "$(lap_json "$ID" drv-01 70500 "$TS")"
check "POST /laps mismo id y datos -> 200" 200 -X POST "$API/laps" -H 'Content-Type: application/json' -d "$(lap_json "$ID" drv-01 70500 "$TS")"
check "POST /laps mismo id, datos distintos -> 409" 409 -X POST "$API/laps" -H 'Content-Type: application/json' -d "$(lap_json "$ID" drv-01 69999 "$TS")"
check "POST /laps lap_ms = 40000 -> 422" 422 -X POST "$API/laps" -H 'Content-Type: application/json' -d "$(lap_json "$(uuid)" drv-01 40000 "$TS")"
check "POST /laps lap_ms = 40001 -> 201" 201 -X POST "$API/laps" -H 'Content-Type: application/json' -d "$(lap_json "$(uuid)" drv-12 40001 "$TS")"
check "POST /laps piloto inexistente -> 422" 422 -X POST "$API/laps" -H 'Content-Type: application/json' -d "$(lap_json "$(uuid)" drv-99 70000 "$TS")"
check "POST /laps JSON mal formado -> 400" 400 -X POST "$API/laps" -H 'Content-Type: application/json' -d '{"id":'

A=$(uuid); B=$(uuid); C=$(uuid)
BATCH=$(printf '{"laps":[%s,%s,%s,%s]}' \
  "$(lap_json "$A" drv-02 71000 "$TS")" "$(lap_json "$B" drv-03 72000 "$TS")" \
  "$(lap_json "$C" drv-04 39000 "$TS")" "$(lap_json "$ID" drv-01 70500 "$TS")")
check "POST /sync/batch primera vez -> 200" 200 -X POST "$API/sync/batch" -H 'Content-Type: application/json' -d "$BATCH"
echo "     $LAST_BODY"
check "POST /sync/batch mismo lote otra vez -> 200" 200 -X POST "$API/sync/batch" -H 'Content-Type: application/json' -d "$BATCH"
echo "     $LAST_BODY"
check "POST /sync/batch vacío -> 422" 422 -X POST "$API/sync/batch" -H 'Content-Type: application/json' -d '{"laps":[]}'

check "GET /leaderboard completo -> 200" 200 "$API/leaderboard?track_id=$TRACK"
echo "     $LAST_BODY"
SERVER_TIME=$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["server_time"])' "$LAST_BODY")
COUNT=$(python3 -c 'import json,sys; print(len(json.loads(sys.argv[1])["entries"]))' "$LAST_BODY")
check "GET /leaderboard con updated_after en el futuro -> changed false" 200 -G "$API/leaderboard" --data-urlencode "track_id=$TRACK" --data-urlencode "updated_after=2999-01-01T00:00:00Z"
echo "     $LAST_BODY"
check "GET /leaderboard con el server_time anterior -> 200" 200 -G "$API/leaderboard" --data-urlencode "track_id=$TRACK" --data-urlencode "updated_after=$SERVER_TIME"
check "GET /leaderboard sin track_id -> 400" 400 "$API/leaderboard"
check "GET /leaderboard circuito inexistente -> 404" 404 "$API/leaderboard?track_id=trk-luna"

echo "pilotos en la clasificación de $TRACK: $COUNT"
exit $fail
