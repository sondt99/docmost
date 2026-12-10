#!/usr/bin/env bash
# End-to-end check of a built image that has the EE slot add-ons installed.
# Starts the image against an empty, throwaway database and exercises DOCX
# export, public-space appearance and TRASH_RETENTION_DAYS over the real HTTP
# API. Exits non-zero if anything is not as expected.
#
#   ./ee-slot-e2e/run.sh docmost-local:<tag>
#
# The three containers share one network namespace created with --network none,
# so the instance is not reachable from outside and cannot call out. Needs
# docker, python3, and the postgres:18-alpine and redis:8-alpine images.
set -uo pipefail
IMAGE="${1:?usage: run.sh <image>}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT="$(mktemp -d)"
P="eeslot$$"
FAILED=0
cleanup() { docker rm -f $P-app $P-redis $P-pg >/dev/null 2>&1; rm -rf "$OUT"; }
trap cleanup EXIT

expect() { # expect <what> <actual> <wanted>
  if [[ "$2" == "$3" ]]; then echo "ok    $1"; else echo "FAIL  $1: got [$2], wanted [$3]"; FAILED=1; fi
}

docker run -d --name $P-pg --network none -e POSTGRES_USER=docmost -e POSTGRES_PASSWORD=e2e \
  -e POSTGRES_DB=docmost postgres:18-alpine >/dev/null 2>&1
docker run -d --name $P-redis --network container:$P-pg redis:8-alpine >/dev/null 2>&1
for _ in $(seq 1 60); do docker exec $P-pg pg_isready -U docmost -h 127.0.0.1 >/dev/null 2>&1 && break; sleep 1; done

start_app() { # extra docker-run arguments, e.g. -e TRASH_RETENTION_DAYS=14
  docker rm -f $P-app >/dev/null 2>&1
  docker run -d --name $P-app --network container:$P-pg \
    -e APP_URL=http://localhost:3000 -e APP_SECRET="$(printf 'e2e%.0s' $(seq 1 16))" \
    -e DATABASE_URL=postgresql://docmost:e2e@127.0.0.1:5432/docmost -e REDIS_URL=redis://127.0.0.1:6379 \
    -e DISABLE_TELEMETRY=true -e BETA_PUBLIC_SPACES=true "$@" "$IMAGE" >/dev/null 2>&1
  for _ in $(seq 1 90); do
    docker exec $P-app curl -fsS http://127.0.0.1:3000/api/health >/dev/null 2>&1 && return 0
    sleep 1
  done
  echo "FAIL  the app did not start"; docker logs --tail 40 $P-app; exit 1
}
# status <path> <json> [anon]  -> HTTP status; the body is left in $OUT/body
status() {
  local jar=(-b /tmp/cj -c /tmp/cj); [[ "${3:-}" == anon ]] && jar=()
  docker exec $P-app curl -sS "${jar[@]}" -o /tmp/body -w '%{http_code}' \
    -H 'content-type: application/json' -X POST "http://127.0.0.1:3000/api$1" -d "$2"
  docker exec $P-app cat /tmp/body >"$OUT/body"
}
field() { python3 -c "import json,sys; d=json.load(open(sys.argv[1])); print(eval('d'+sys.argv[2]))" "$OUT/body" "$1"; }
sql() { docker exec $P-pg psql -U docmost -d docmost -h 127.0.0.1 -At -c "$1"; }
slot_log() { docker logs $P-app 2>&1 | grep -o '"context":"TrashRetentionService","msg":"[^"]*' | tail -1; }
LOGIN='{"email":"e2e@example.com","password":"e2e-password-1"}'

echo "--- trash retention"
start_app -e TRASH_RETENTION_DAYS=14
expect "workspace set up" "$(status /auth/setup '{"name":"E2E","email":"e2e@example.com","password":"e2e-password-1","workspaceName":"e2e"}')" 200
start_app -e TRASH_RETENTION_DAYS=14
expect "TRASH_RETENTION_DAYS=14 is written at start" "$(sql 'select trash_retention_days from workspaces')" 14
[[ "$(slot_log)" == *"Trash is kept for 14 days"* ]]; expect "the start-up log says so" $? 0
expect "login" "$(status /auth/login "$LOGIN")" 200
expect "upstream's licensed retention setting stays shut" "$(status /workspace/update '{"trashRetentionDays":3}')" 403
expect "and did not change the value" "$(sql 'select trash_retention_days from workspaces')" 14

echo "--- licence flags"
expect "entitlements" "$(status /workspace/entitlements '{}')" 200
expect "tier stays free" "$(field "['data']['tier']")" free
expect "exactly the two slot features" "$(field "['data']['features']" | python3 -c "import sys,ast; print(','.join(sorted(ast.literal_eval(sys.stdin.read()))))")" "export:docx,public-space:appearance"
expect "an unrelated licensed setting stays shut" "$(status /workspace/update '{"allowPersonalSpaces":true}')" 403

echo "--- DOCX export"
status /spaces '{}' >/dev/null; SPACE="$(field "['data']['items'][0]['id']")"; SLUG="$(field "['data']['items'][0]['slug']")"
status /pages/create "{\"spaceId\":\"$SPACE\",\"title\":\"Báo cáo kiểm thử E2E\"}" >/dev/null; PAGE="$(field "['data']['id']")"
docker cp "$HERE/probe.png" $P-app:/tmp/probe.png >/dev/null
docker exec $P-app curl -sS -b /tmp/cj -F "pageId=$PAGE" -F "file=@/tmp/probe.png;type=image/png" \
  http://127.0.0.1:3000/api/files/upload >"$OUT/body"
ATT="$(python3 -c "import json,sys; d=json.load(open(sys.argv[1])); print(d.get('data',d)['id'])" "$OUT/body")"
BODY="$(python3 - "$PAGE" "$ATT" <<'PY'
import json, sys
page, att = sys.argv[1], sys.argv[2]
t = lambda s, *marks: {"type": "text", "text": s, **({"marks": [{"type": m} for m in marks]} if marks else {})}
para = lambda *runs: {"type": "paragraph", "content": list(runs)}
cell = lambda kind, s: {"type": kind, "content": [para(t(s))]}
doc = {"type": "doc", "content": [
    {"type": "heading", "attrs": {"level": 2}, "content": [t("Phần mở đầu")]},
    para(t("Đoạn văn tiếng Việt có dấu, "), t("in đậm", "bold"), t(" và "), t("mã lệnh", "code"), t(".")),
    {"type": "image", "attrs": {"src": f"/api/files/{att}/probe.png", "attachmentId": att, "width": "100%", "align": "center"}},
    {"type": "image", "attrs": {"src": "https://example.com/remote.png"}},
    {"type": "bulletList", "content": [{"type": "listItem", "content": [para(t("Mục một"))]},
                                       {"type": "listItem", "content": [para(t("Mục hai"))]}]},
    {"type": "codeBlock", "attrs": {"language": "bash"}, "content": [t("echo MARKER_CODE_42")]},
    {"type": "table", "content": [
        {"type": "tableRow", "content": [cell("tableHeader", "Cột A"), cell("tableHeader", "Cột B")]},
        {"type": "tableRow", "content": [cell("tableCell", "ô 1"), cell("tableCell", "ô 2")]}]},
]}
print(json.dumps({"pageId": page, "content": doc, "operation": "replace", "format": "json"}))
PY
)"
expect "page content written" "$(status /pages/update "$BODY")" 200
sleep 3
CODE="$(docker exec $P-app curl -sS -b /tmp/cj -o /tmp/out.docx -D /tmp/hdr -w '%{http_code}' \
  -H 'content-type: application/json' -X POST http://127.0.0.1:3000/api/docx-export -d "{\"pageId\":\"$PAGE\"}")"
expect "POST /api/docx-export" "$CODE" 200
expect "served as a Word document" "$(docker exec $P-app grep -ic '^content-type: application/vnd.openxmlformats-officedocument.wordprocessingml.document' /tmp/hdr)" 1
docker cp $P-app:/tmp/out.docx "$OUT/out.docx" >/dev/null 2>&1
python3 "$HERE/check_docx.py" "$OUT/out.docx" "$HERE/probe.png" | sed 's/^ok   /ok    docx: /; s/^FAIL /FAIL  docx: /'
[[ ${PIPESTATUS[0]} -eq 0 ]] || FAILED=1
expect "no session is refused" "$(status /docx-export "{\"pageId\":\"$PAGE\"}" anon)" 401
expect "unknown page is not found" "$(status /docx-export '{"pageId":"019ab3c2-1f2e-7a3b-9c4d-5e6f7a8b9c0d"}')" 404
expect "Markdown export still works" "$(status /pages/export "{\"pageId\":\"$PAGE\",\"format\":\"markdown\"}")" 200

echo "--- public-space appearance"
expect "public spaces allowed in the workspace" "$(status /workspace/update '{"allowPublicSpaces":true}')" 200
expect "publishing with colours is accepted" "$(status /public-spaces/publish "{\"spaceId\":\"$SPACE\",\"enabled\":true,\"appearance\":{\"primaryColorLight\":\"#ff5500\",\"primaryColorDark\":\"#00aaff\"}}")" 200
expect "an anonymous visitor can open the space" "$(status /public-spaces/info "{\"spaceSlug\":\"$SLUG\"}" anon)" 200
expect "and is sent the colours" "$(field "['data']['appearance']['primaryColorLight']"),$(field "['data']['appearance']['primaryColorDark']")" "#ff5500,#00aaff"

echo "--- restarts"
start_app
expect "no variable: the stored value stays" "$(sql 'select trash_retention_days from workspaces')" 14
start_app -e TRASH_RETENTION_DAYS=soon
expect "a bad value is ignored" "$(sql 'select trash_retention_days from workspaces')" 14
[[ "$(slot_log)" == *"Ignoring TRASH_RETENTION_DAYS"* ]]; expect "and logged as ignored" $? 0
expect "no errors in the app log" "$(docker logs $P-app 2>&1 | grep -c '"level":"error"')" 0

echo
if [[ $FAILED -eq 0 ]]; then echo "ALL CHECKS PASSED for $IMAGE"; else echo "SOME CHECKS FAILED for $IMAGE"; fi
exit $FAILED
