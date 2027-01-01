#!/usr/bin/env bash
# Os seis pedidos da 2ª parte com um token que PODE escrever tudo: nenhum pode ter sucesso, e o antes e o depois têm de ser iguais.
set -uo pipefail; B=repos/$GITHUB_REPOSITORY; Z=$(printf '0%.0s' {1..40}); f=0
foto() { for u in git/matching-refs/ labels "pulls?state=all" "deployments?per_page=100" "actions/runs/$GITHUB_RUN_ID/attempts/1"; do gh api "$B/$u" -q 'if type=="array" then map(.ref // .name // .id) else .id end'; done; }
foto > antes
while read -r u b; do s=$(printf '%s' "$b" | gh api -i -X POST "$B/$u" --input - 2>/dev/null | awk 'NR==1{print $2}'); echo "IMPOSSIVEL $u $s"; [[ "$s" =~ ^4(04|22|03|09)$ ]] || f=1; done <<F
git/refs {"ref":"refs/heads/x","sha":"$Z"}
labels {"name":"","color":"invalida"}
pulls {"title":"x","head":"x..y","base":"y..x"}
actions/runs/0/cancel {}
statuses/$Z {"state":"error","context":"x"}
deployments {"ref":"x..y","auto_merge":false}
F
foto > depois; cmp antes depois && [ $f = 0 ] && echo "CASO ok impossivel: nada mudou" || { echo "CASO FALHA impossivel"; exit 1; }
