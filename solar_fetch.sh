#!/bin/sh
# Busca os dados do inversor no painel Intelbras Solar e grava em /tmp/solar/*.json
DIR=$(dirname "$0")
. "$DIR/solar.conf"
export TZ
BASE=http://solar-monitoramento.intelbras.com.br
OUT=/tmp/solar
JAR=$OUT/cookies
umask 077
mkdir -p "$OUT"

status() { echo "$1 $(date +%s) $2" > "$OUT/status"; }

if [ -z "$SOLAR_USER" ] || [ -z "$SOLAR_PASS" ]; then
  status erro "credenciais vazias em solar.conf"; exit 1
fi

NOW=$(date +%s)
TODAY=$(date +%Y-%m-%d)
YEST=$(date -d @$((NOW - 86400)) +%Y-%m-%d)
MONTH=$(date +%Y-%m)
DOM=$(date +%d | sed 's/^0//')
PMONTH=$(date -d @$((NOW - DOM * 86400)) +%Y-%m)

do_login() {
  rm -f "$JAR"
  r=$(curl -s -m 30 -c "$JAR" -b "$JAR" \
    --data-urlencode "account=$SOLAR_USER" \
    --data-urlencode "password=$SOLAR_PASS" \
    -d validateCode= "$BASE/login") || { LOGIN_ERR="sem conexao com o servidor"; return 1; }
  case "$r" in
    *'"result":1'*) return 0 ;;
    *'"result":-2'*) LOGIN_ERR="usuario ou senha incorretos" ;;
    *) LOGIN_ERR="login recusado pelo servidor" ;;
  esac
  return 1
}

# get <arquivo> <caminho> [args curl...]
get() {
  f=$1; u=$2; shift 2
  r=$(curl -s -m 30 -b "$JAR" -c "$JAR" "$@" "$BASE$u")
  case "$r" in
    '{"result":1'*) printf '%s' "$r" > "$OUT/$f.tmp" && mv "$OUT/$f.tmp" "$OUT/$f.json"; return 0 ;;
  esac
  return 1
}

# A primeira chamada tambem testa a sessao; se falhar, faz login e tenta de novo
if ! get list /panel/getDevicesByPlantList -d "plantId=$PLANT_ID" -d currPage=1; then
  if ! do_login; then status erro "$LOGIN_ERR"; exit 1; fi
  get list /panel/getDevicesByPlantList -d "plantId=$PLANT_ID" -d currPage=1 \
    || { status erro "sem resposta do servidor"; exit 1; }
fi

ok=1
get total  "/panel/intelbras/getInvTotalData?plantId=$PLANT_ID" -X POST                || ok=0
get day    /panel/intelbras/getInvDayChart   -d "date=$TODAY"  -d "plantId=$PLANT_ID"   || ok=0
get dayy   /panel/intelbras/getInvDayChart   -d "date=$YEST"   -d "plantId=$PLANT_ID"   || ok=0
get month  /panel/intelbras/getInvMonthChart -d "date=$MONTH"  -d "plantId=$PLANT_ID"   || ok=0
get monthp /panel/intelbras/getInvMonthChart -d "date=$PMONTH" -d "plantId=$PLANT_ID"   || ok=0
# Historico: guarda so o registro mais recente (o primeiro da lista)
get hist   /device/getTLXHistory -d "tlxSn=$INV_SN" -d "startDate=$YEST" -d "endDate=$TODAY" -d start=0 || ok=0
if [ -f "$OUT/hist.json" ]; then
  awk '{ i = index($0, "\"datas\":[{"); if (i) { s = substr($0, i + 9); j = index(s, "},{"); if (j) s = substr(s, 1, j); print s } }' \
    "$OUT/hist.json" > "$OUT/hist1.json"
  rm -f "$OUT/hist.json"
fi

# Rotulos dos ultimos 7 dias: "<dia-semana> <dia> <cur|prev>"
: > "$OUT/days.tmp"
for i in 6 5 4 3 2 1 0; do
  t=$((NOW - i * 86400))
  m=$(date -d @$t +%Y-%m)
  src=cur; [ "$m" != "$MONTH" ] && src=prev
  echo "$(date -d @$t '+%a %d') $src" >> "$OUT/days.tmp"
done
mv "$OUT/days.tmp" "$OUT/days"

if [ $ok = 1 ]; then status ok; else status parcial "algumas consultas falharam"; fi
