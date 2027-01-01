#!/usr/bin/env bash
# conferir-token.sh <dono/repo>...   O token vem em GH_TOKEN (nunca em argumento). Não grava nada.
# Prova que ele lê o necessário e NÃO escreve. Saída 0 só com tudo comprovado; dúvida conta como reprovação.
#
# NADA aqui pode criar, mudar ou apagar, nem com um token de administrador:
#  1ª parte, só consultas (GET). Inclui abrir a conversa de envio do git, que só lista os ramos. Se algo falhar, para aqui.
#  2ª parte, pedidos impossíveis PELA FORMA, não por sorte:
#    ramo novo      aponta para o commit 000…0, que o git reserva para "nenhum"
#    rótulo         sem nome e com cor inválida
#    pull request   entre ramos "x..y" e "y..x"; o git proíbe ".." em nome de ramo, então nunca existirão
#    Actions        cancelar a execução 0; a numeração começa em 1
#    situação       do commit 000…0
#    implantação    de "x..y", com a junção automática desligada
#  Na 2ª parte, a primeira resposta diferente da esperada interrompe tudo.
# Só vale como negado: 403 + o motivo "token sem acesso" + a permissão exata que faltou. O resto é INCONCLUSIVO e reprova.
{ # o bloco inteiro é lido antes de começar: trocar o arquivo durante a execução não a afeta
set -uo pipefail; set +xv; umask 077
[ -n "${GH_TOKEN:-}" ] && [ $# -gt 0 ] || { echo "falta o token ou o repositório"; exit 2; }
for r in "$@"; do [[ "$r" =~ ^[A-Za-z0-9-]+/[A-Za-z0-9_.-]+$ ]] || { echo "repositório inválido"; exit 2; }; done
T="$(mktemp -d)" && [ -d "$T" ] || { echo "sem pasta temporária; nada foi conferido"; exit 2; }; trap 'rm -rf "$T"' EXIT
unset GH_DEBUG DEBUG GH_HOST GH_REPO GITHUB_TOKEN GH_ENTERPRISE_TOKEN GITHUB_ENTERPRISE_TOKEN; export GH_CONFIG_DIR="$T/gh" GH_PROMPT_DISABLED=1     # nenhuma configuração sua interfere
readonly Z=0000000000000000000000000000000000000000; ruim=0; AMB=0
diz() { printf '  %-13s %-26s %s\n' "$1" "$2" "${3:-}"; [ "$1" = ok ] || [ "$1" = aviso ] || ruim=1; }
pede() { # método, endereço, corpo → S (situação), H (permissão exigida), M (motivo). Sem resposta completa, S fica vazio
  local a=(--hostname github.com -i -X "$1" "$2" -H "Accept: application/vnd.github+json") l; S=""; H=""; M=""; [ -z "$3" ] || a+=(--input -)
  l="$(printf '%s' "$3" | timeout 30 gh api "${a[@]}" 2>/dev/null | tr -d '\r\0'; [ "${PIPESTATUS[1]}" -lt 2 ] && printf '\nFIM')"
  [ "${l##*$'\n'}" = FIM ] || return 0      # a resposta do GitHub não termina com quebra de linha; sem o FIM, ela veio incompleta
  S="$(awk 'NR==1 && $1 ~ /^HTTP/ {print $2}' <<<"$l")"; H="$(sed -n '1,/^$/p' <<<"$l" | grep -i '^x-accepted-github-permissions:' | cut -d: -f2-)"; M="$(sed '1,/^$/d' <<<"$l" | grep -o '"message": *"[^"]*"' | head -1 | cut -d'"' -f4)"; }
le() { pede GET "$2" ""; [ "$S" = 200 ] && diz ok "lê $1" || diz FALHA "lê $1" "resposta ${S:-vazia}: $M"; }
negado() { [ "$S" = 403 ] && [[ "$M" =~ ^Resource\ not\ accessible\ by\ (personal\ access\ token|integration)$ ]] && [[ " ${H//[,;]/ } " == *" $1 "* ]]; }      # $1 = permissão=nível, exato
sem_acesso() { pede GET "$3" ""; if negado "$2"; then diz ok "sem acesso: $1"; elif [ "$S" = 200 ]; then diz EXCESSO "sem acesso: $1" "o token alcança; retire essa permissão"; else diz INCONCLUSIVO "sem acesso: $1" "resposta ${S:-vazia}: $M"; fi; }
fim() { echo "RESULTADO: REPROVADO. Nada foi gravado."; exit 1; }
nao_escreve() { pede POST "$3" "$4"; if negado "$2=write"; then diz ok "não escreve: $1"; else diz INCONCLUSIVO "não escreve: $1" "resposta ${S:-vazia}: $M"; echo "Interrompi: não faço mais nenhum pedido com este token."; fim; fi; }
git_() { curl -q -s -m 30 -o /dev/null -w '%{http_code}' -K <(printf 'user = "x-access-token:%s"\n' "$GH_TOKEN") "https://github.com/$1.git/info/refs?service=$2"; }
echo "1ª parte: só consultas"
for r in "$@"; do echo "$r"; B="repos/$r"
  le "código" "$B/commits?per_page=1"; le "pull requests" "$B/pulls?per_page=1"; le issues "$B/issues?per_page=1"; le "execuções (Actions)" "$B/actions/runs?per_page=1"; le "situação dos commits" "$B/commits/HEAD/status"
  pede GET "$B/commits/HEAD/check-runs?per_page=1" ""; [ "$S" = 200 ] && diz ok "lê checks" || diz aviso "lê checks" "não (${S:-vazia}); os resultados dos testes saem de Actions"
  L="$(git_ "$r" git-upload-pack)"; E="$(git_ "$r" git-receive-pack)"
  [ "$L" = 200 ] && diz ok "git fetch" || diz FALHA "git fetch" "resposta $L"
  [ "$L$E" = 200403 ] && diz ok "não escreve: git push" || diz INCONCLUSIVO "não escreve: git push" "resposta $E"
  sem_acesso segredos secrets=read "$B/actions/secrets"; sem_acesso "variáveis" actions_variables=read "$B/actions/variables"
  sem_acesso "segredos do Dependabot" dependabot_secrets=read "$B/dependabot/secrets"; sem_acesso "segredos do Codespaces" codespaces_secrets=write "$B/codespaces/secrets"
  sem_acesso webhooks repository_hooks=read "$B/hooks"; sem_acesso "administração" administration=read "$B/keys"
  # ambientes: só dá para perguntar por um que exista. A permissão é a mesma em todos os repositórios do token.
  A="$(timeout 30 gh api --hostname github.com "$B/environments?per_page=1" -q '(.environments[0].name // "") | @uri' 2>/dev/null)" || A="?"
  if [[ "$A" =~ ^[A-Za-z0-9_.~%-]+$ ]]; then sem_acesso ambientes environments=read "$B/environments/$A/secrets"; AMB=1
  elif [ -z "$A" ]; then diz aviso "sem acesso: ambientes" "este repositório não tem ambiente para perguntar"; else diz INCONCLUSIVO "sem acesso: ambientes" "não consegui listar"; fi
done
[ "$AMB" = 1 ] || { echo "nenhum repositório tinha ambiente: acesso a ambientes não comprovado"; ruim=1; }
[ $ruim = 0 ] || { echo "A 2ª parte não foi feita."; fim; }
echo "2ª parte: pedidos impossíveis, para ver se o GitHub nega por falta de permissão"
for r in "$@"; do echo "$r"; B="repos/$r"
  nao_escreve "ramos e código" contents "$B/git/refs" "{\"ref\":\"refs/heads/x\",\"sha\":\"$Z\"}"
  nao_escreve issues issues "$B/labels" '{"name":"","color":"invalida"}'
  nao_escreve "pull requests" pull_requests "$B/pulls" '{"title":"x","head":"x..y","base":"y..x"}'
  nao_escreve Actions actions "$B/actions/runs/0/cancel" '{}'
  nao_escreve "situação dos commits" statuses "$B/statuses/$Z" '{"state":"error","context":"x"}'
  nao_escreve "implantações" deployments "$B/deployments" '{"ref":"x..y","auto_merge":false}'
done
echo "RESULTADO: lê o necessário e não escreve"; exit 0
}
