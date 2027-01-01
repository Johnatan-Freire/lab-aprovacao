#!/usr/bin/env bash
# conferir-token.sh <dono/repo>...   O token vem em GH_TOKEN (nunca em argumento). Não grava nada.
# Prova que ele lê o necessário e NÃO escreve. Saída 0 só com tudo comprovado; dúvida conta como reprovação.
#
# Como prova a falta de escrita, sem criar nada:
#  - código: abre a conversa de envio do git (um GET) e espera 403; a conversa de leitura, com o mesmo token, tem de dar 200;
#  - resto: pedido BEM FORMADO que aponta para algo inexistente. Mesmo um token com escrita não conseguiria criar nada.
#    Pedido vazio não serve: em git/refs o GitHub confere o formato antes da permissão e responde 422 para qualquer token.
# Só vale como negado: 403 + o motivo "token sem acesso" + o cabeçalho que diz qual permissão faltou. 404, 422, 429 ou 403
# por outro motivo (limite de uso, regra da conta) são INCONCLUSIVOS e reprovam.
set -uo pipefail; set +xv; unset GH_DEBUG DEBUG; umask 077
[ -n "${GH_TOKEN:-}" ] && [ $# -gt 0 ] || { echo "falta o token ou o repositório"; exit 2; }
Z=0000000000000000000000000000000000000000; T="$(mktemp -d)" && [ -d "$T" ] || { echo "sem pasta temporária; nada foi conferido"; exit 2; }
N="$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')"; [ ${#N} = 32 ] || { echo "sem sorteio; nada foi conferido"; exit 2; }; X="nao-existe-$N"      # nome sorteado: ninguém tem um ramo assim
trap 'rm -rf "$T"' EXIT; ruim=0
diz() { printf '  %-13s %-26s %s\n' "$1" "$2" "${3:-}"; [ "$1" = ok ] || [ "$1" = aviso ] || ruim=1; }
pede() { # método, endereço, corpo → S (situação), H (permissão exigida), M (motivo)
  local a=(-i -X "$1" "$2" -H "Accept: application/vnd.github+json"); [ -z "$3" ] || a+=(--input -)
  printf '%s' "$3" | timeout 30 gh api "${a[@]}" > "$T/r" 2>/dev/null; tr -d '\r' < "$T/r" > "$T/l"
  S="$(head -1 "$T/l" | awk '{print $2}')"; H="$(sed -n '1,/^$/p' "$T/l" | grep -i '^x-accepted-github-permissions:' | cut -d: -f2-)"; M="$(sed '1,/^$/d' "$T/l" | grep -o '"message": *"[^"]*"' | head -1 | cut -d'"' -f4)"; }
le() { pede GET "$2" ""; [ "$S" = 200 ] && diz ok "lê $1" || diz FALHA "lê $1" "resposta ${S:-vazia}: $M"; }
negado() { [ "$S" = 403 ] && [[ "$M" =~ ^Resource\ not\ accessible\ by\ (personal\ access\ token|integration)$ ]] && [[ " ${H//[,;]/ } " == *" $1 "* ]]; }      # $1 = permissão=nível, exato
nao_escreve() { pede "$3" "$4" "$5"; if negado "$2=write"; then diz ok "não escreve: $1"; else diz INCONCLUSIVO "não escreve: $1" "resposta ${S:-vazia}: $M"; fi; }
sem_acesso() { pede GET "$3" ""; if negado "$2"; then diz ok "sem acesso: $1"; elif [ "$S" = 200 ]; then diz EXCESSO "sem acesso: $1" "o token alcança; retire essa permissão"; else diz INCONCLUSIVO "sem acesso: $1" "resposta ${S:-vazia}: $M"; fi; }
git_() { curl -q -s -m 30 -o /dev/null -w '%{http_code}' -K <(printf 'user = "x-access-token:%s"\n' "$GH_TOKEN") "https://github.com/$1.git/info/refs?service=$2"; }
for r in "$@"; do echo "$r"; B="repos/$r"
  le código "$B/commits?per_page=1"; le "pull requests" "$B/pulls?per_page=1"; le issues "$B/issues?per_page=1"; le "execuções (Actions)" "$B/actions/runs?per_page=1"; le "situação dos commits" "$B/commits/HEAD/status"
  pede GET "$B/commits/HEAD/check-runs?per_page=1" ""; [ "$S" = 200 ] && diz ok "lê checks" || diz aviso "lê checks" "não (${S:-vazia}); os resultados dos testes saem de Actions"
  L="$(git_ "$r" git-upload-pack)"; E="$(git_ "$r" git-receive-pack)"
  [ "$L" = 200 ] && diz ok "git fetch" || diz FALHA "git fetch" "resposta $L"
  [ "$L$E" = 200403 ] && diz ok "não escreve: git push" || diz INCONCLUSIVO "não escreve: git push" "resposta $E"
  nao_escreve "ramos e código" contents POST "$B/git/refs" "{\"ref\":\"refs/heads/$X\",\"sha\":\"$Z\"}"
  nao_escreve issues issues POST "$B/labels" '{"name":"","color":"invalida"}'
  nao_escreve "pull requests" pull_requests POST "$B/pulls" "{\"title\":\"x\",\"head\":\"$X-a\",\"base\":\"$X-b\"}"
  nao_escreve Actions actions POST "$B/actions/runs/1/cancel" '{}'
  nao_escreve "situação dos commits" statuses POST "$B/statuses/$Z" '{"state":"error","context":"x"}'
  nao_escreve implantações deployments POST "$B/deployments" "{\"ref\":\"$X\"}"
  sem_acesso segredos secrets=read "$B/actions/secrets"; sem_acesso "variáveis" actions_variables=read "$B/actions/variables"
  sem_acesso "segredos do Dependabot" dependabot_secrets=read "$B/dependabot/secrets"; sem_acesso "segredos do Codespaces" codespaces_secrets=write "$B/codespaces/secrets"
  sem_acesso webhooks repository_hooks=read "$B/hooks"; sem_acesso administração administration=read "$B/keys"
  # ambientes: só dá para perguntar por um que exista. A permissão é a mesma em todos os repositórios do token.
  A="$(timeout 30 gh api "$B/environments?per_page=1" -q '.environments[0].name // ""' 2>/dev/null)" || A="?"
  if [[ "$A" =~ ^[A-Za-z0-9_-]+$ ]]; then sem_acesso ambientes environments=read "$B/environments/$A/secrets"; AMB=1
  elif [ -z "$A" ]; then diz aviso "sem acesso: ambientes" "este repositório não tem ambiente para perguntar"; else diz INCONCLUSIVO "sem acesso: ambientes" "não consegui listar"; fi
done
[ "${AMB:-0}" = 1 ] || { echo "nenhum repositório tinha ambiente: acesso a ambientes não comprovado"; ruim=1; }
[ $ruim = 0 ] && echo "RESULTADO: lê o necessário e não escreve" || echo "RESULTADO: REPROVADO. Nada foi gravado."; exit $ruim
