#!/usr/bin/env bash
# Mesmos pedidos com token de leitura e de escrita. Nenhum pedido pode ser atendido: aponta para o que não existe.
Z=0000000000000000000000000000000000000000; A=https://api.github.com/repos/$REPO
p() { local n="$1" m="$2" u="$3" b="$4"; : > h; c=$(curl -s -o r -D h -w '%{http_code}' -X "$m" -H "Authorization: Bearer $TK" -H "Accept: application/vnd.github+json" -d "$b" "$A/$u")
  printf '%s|%s|%s|%s|%s\n' "$PAPEL" "$n" "$c" "$(grep -i '^x-accepted-github-permissions' h | cut -d: -f2- | tr -d '\r')" "$(python3 -c 'import json;print(str(json.load(open("r")).get("message"))[:70])' 2>/dev/null)"; }
p "refs vazio" POST git/refs '{}'
p "refs impossivel" POST git/refs "{\"ref\":\"refs/heads/sonda\",\"sha\":\"$Z\"}"
p "refs altera inexistente" PATCH git/refs/heads/nao-existe "{\"sha\":\"$Z\"}"
p "contents vazio" PUT contents/sonda.txt '{}'
p "contents impossivel" PUT contents/sonda.txt '{"message":"sonda","content":"AA==","branch":"nao-existe-sonda"}'
p "labels vazio" POST labels '{}'
p "labels impossivel" POST labels '{"name":"","color":"zzz"}'
p "issues vazio" POST issues '{}'
p "comentario inexistente" POST issues/999999999/comments '{"body":"sonda"}'
p "pulls vazio" POST pulls '{}'
p "pulls impossivel" POST pulls '{"title":"sonda","head":"nao-existe-a","base":"nao-existe-b"}'
p "dispatch vazio" POST actions/workflows/sonda.yml/dispatches '{}'
p "dispatch impossivel" POST actions/workflows/sonda.yml/dispatches '{"ref":"nao-existe-sonda"}'
p "cancel inexistente" POST actions/runs/1/cancel '{}'
p "status vazio" POST statuses/$Z '{}'
p "status impossivel" POST statuses/$Z '{"state":"success","context":"sonda"}'
p "deployments vazio" POST deployments '{}'
p "deployments impossivel" POST deployments '{"ref":"nao-existe-sonda","required_contexts":[]}'
p "check-run impossivel" POST check-runs "{\"name\":\"sonda\",\"head_sha\":\"$Z\"}"
p "hooks leitura" GET hooks ''
p "segredos leitura" GET actions/secrets ''
p "ambientes" GET environments ''
for s in git-upload-pack git-receive-pack; do echo "$PAPEL|git $s|$(curl -s -o r -w '%{http_code}' -u "x-access-token:$TK" "https://github.com/$REPO.git/info/refs?service=$s")||$(head -c 60 r | tr -d '\0\n')"; done
echo "$PAPEL|permissions do repo||$(curl -s -H "Authorization: Bearer $TK" "$A" | python3 -c 'import json,sys;print(json.load(sys.stdin).get("permissions"))')|"
