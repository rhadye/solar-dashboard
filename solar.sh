#!/bin/sh
# Dashboard ANSI de producao solar com dados reais do painel Intelbras Solar.
# Uso: sh solar.sh        -> desenha uma vez com os dados de /tmp/solar
#      sh solar.sh run    -> busca dados a cada FETCH_INTERVAL s e redesenha a cada RENDER_INTERVAL s
DIR=$(cd "$(dirname "$0")" && pwd)
. "$DIR/solar.conf"
export TZ
T=/dev/tty0
DATA=/tmp/solar
E=$(printf '\033')

render() {
  now=${SOLAR_NOW:-$(date '+%Y-%m-%d %H:%M:%S')}
  awk -v E="$E" -v D="$DATA" -v NOW="$now" -v FI="${FETCH_INTERVAL:-300}" -v EP="$(date +%s)" '
function at(r, c, s) { printf "%s[%d;%dH%s", E, r, c, s }
function sp(n,   s, i) { s = ""; for (i = 0; i < n; i++) s = s " "; return s }
function rep(ch, n,   s, i) { s = ""; for (i = 0; i < n; i++) s = s ch; return s }
function blk(code, n) { if (n <= 0) return ""; return E "[" code "m" sp(n) E "[0m" }
function slurp(f,   l, s) { s = ""; while ((getline l < f) > 0) s = s l; close(f); return s }
function jget(s, k,   i, r) {
  i = index(s, "\"" k "\":"); if (!i) return ""
  r = substr(s, i + length(k) + 3)
  if (substr(r, 1, 1) == "\"") { r = substr(r, 2); return substr(r, 1, index(r, "\"") - 1) }
  if (match(r, /^[^,}]*/)) return substr(r, 1, RLENGTH)
  return ""
}
function jarr(s, k, A,   i, r) {
  i = index(s, "\"" k "\":["); if (!i) return 0
  r = substr(s, i + length(k) + 4); r = substr(r, 1, index(r, "]") - 1)
  return split(r, A, ",")
}
function num(x) { return (x == "" || x == "null") ? 0 : x + 0 }
function bigdigits(r, c, str,   i, ch, p, rows, x, row, px, line) {
  for (row = 1; row <= 5; row++) {
    x = c
    for (i = 1; i <= length(str); i++) {
      ch = substr(str, i, 1); split(F[ch], rows, "|"); p = rows[row]; line = ""
      for (px = 1; px <= length(p); px++) {
        if (substr(p, px, 1) == "#") line = line BIG; else line = line "  "
      }
      at(r + row - 1, x, line); x += length(p) * 2 + 2
    }
  }
}
function pad(s, n) { return sprintf("%-" n "s", s) }

BEGIN {
  F["0"] = "###|#.#|#.#|#.#|###"; F["1"] = ".#.|##.|.#.|.#.|###"
  F["2"] = "###|..#|###|#..|###"; F["3"] = "###|..#|###|..#|###"
  F["4"] = "#.#|#.#|###|..#|..#"; F["5"] = "###|#..|###|..#|###"
  F["6"] = "###|#..|###|#.#|###"; F["7"] = "###|..#|..#|..#|..#"
  F["8"] = "###|#.#|###|#.#|###"; F["9"] = "###|#.#|###|..#|###"
  F["."] = ".|.|.|.|#"
  BIG = E "[43m  " E "[0m"
  split("Mon Tue Wed Thu Fri Sat Sun", en, " "); split("Seg Ter Qua Qui Sex Sab Dom", pt, " ")
  for (i = 1; i <= 7; i++) PT[en[i]] = pt[i]

  list = slurp(D "/list.json"); tot = slurp(D "/total.json"); hist = slurp(D "/hist1.json")
  nd = jarr(slurp(D "/day.json"), "pac", P); ny = jarr(slurp(D "/dayy.json"), "pac", Y)
  nm = jarr(slurp(D "/month.json"), "energy", M); np = jarr(slurp(D "/monthp.json"), "energy", MP)
  getline st < (D "/status"); close(D "/status")
  split(st, S, " ")

  hh = substr(NOW, 12, 2) + 0; mi = substr(NOW, 15, 2) + 0
  clock = substr(NOW, 9, 2) "/" substr(NOW, 6, 2) "/" substr(NOW, 1, 4) " " substr(NOW, 12, 8)

  nominal = num(jget(list, "nominalPower")); if (nominal <= 0) nominal = 4600
  stat = jget(list, "status")
  pac = num(jget(list, "pac"))
  if (stat == "-1") pac = 0
  eday = num(jget(tot, "eToday")); etot = num(jget(tot, "eTotal"))
  emon = num(jget(list, "eMonth")); mtoday = num(jget(tot, "mToday")); mtot = num(jget(tot, "mTotal"))
  money = jget(tot, "mUnitText"); if (money == "") money = "R$"
  last = jget(list, "lastUpdateTime")
  model = jget(list, "deviceModel"); plant = jget(list, "plantName")

  # ---------- cabecalho ----------
  s = sprintf(" * SOLAR MONITOR  |  %s  |  %s  |  %.1f kW", plant == "" ? "?" : plant, model == "" ? "?" : model, nominal / 1000)
  lbl = clock " "
  at(1, 1, E "[44;1;37m" s sp(99 - length(s) - length(lbl)) lbl E "[0m")

  if (list == "") {
    at(18, 30, E "[1;33mAguardando dados do servidor..." E "[0m")
    if (S[1] == "aguardando") at(20, 30, E "[33mAguardando " substr(st, length(S[1] S[2]) + 3) "..." E "[0m")
    if (S[1] == "erro") at(20, 30, E "[1;31mErro: " substr(st, length(S[1] S[2]) + 3) E "[0m")
    exit
  }

  # ---------- potencia atual ----------
  at(3, 3, E "[1;33mPOTENCIA ATUAL" E "[0m")
  bigdigits(4, 3, sprintf("%.2f", pac / 1000))
  at(8, 31, E "[1;37mkW" E "[0m")
  at(9, 3, pad(sprintf("de %.1f kW  (%d%% da capacidade)", nominal / 1000, pac / nominal * 100), 33))

  # ---------- curva do dia: pico, sol, medias por hora ----------
  peak = 0; peakI = -1; sun = 0
  for (i = 1; i <= nd; i++) {
    v = P[i]; if (v == "null" || v == "") continue
    v += 0; h = int((i - 1) / 12); HS[h] += v; HC[h]++
    if (v > peak) { peak = v; peakI = i - 1 }
    if (v >= 1000) sun += 5
  }
  for (i = 1; i <= ny; i++) {
    v = Y[i]; if (v == "null" || v == "") continue
    h = int((i - 1) / 12); YS[h] += v; YC[h]++
  }

  # ---------- energia ----------
  at(3, 38, E "[1;33mENERGIA HOJE" E "[0m")
  at(4, 38, sprintf("%s[1;37m%-14s%s[0m", E, sprintf("%.1f kWh", eday), E))
  if (peakI >= 0) s = sprintf("%.2f kW as %02d:%02d", peak / 1000, int(peakI / 12), (peakI % 12) * 5); else s = "--"
  at(5, 38, pad("Pico : " s, 34))
  at(6, 38, pad(sprintf("Mes  : %.1f kWh", emon), 34))
  at(7, 38, pad(sprintf("Total: %.2f MWh", etot / 1000), 34))
  at(8, 38, pad(sprintf("Sol  : %dh%02dm acima de 1 kW", int(sun / 60), sun % 60), 34))

  # ---------- inversor ----------
  at(3, 75, E "[1;33mINVERSOR" E "[0m")
  if (stat == "1") b = E "[42;1;37m ONLINE  "
  else if (stat == "0") b = E "[43;1;37m AGUARDANDO "
  else if (stat == "-1") b = E "[41;1;37m DESCONECTADO "
  else b = E "[41;1;37m FALHA (" stat ") "
  at(4, 75, pad("", 24)); at(4, 75, b E "[0m")
  at(5, 75, pad(sprintf("Temp  %.1f C", num(jget(hist, "temp1"))), 24))
  at(6, 75, pad(sprintf("Rede  %.1f V", num(jget(hist, "vac1"))), 24))
  at(7, 75, pad(sprintf("Freq  %.2f Hz", num(jget(hist, "fac"))), 24))
  if (last != "") s = substr(last, 9, 2) "/" substr(last, 6, 2) " " substr(last, 12, 5); else s = "--"
  at(8, 75, pad("Leitura " s, 24))

  # ---------- linha de status da coleta ----------
  age = int((EP - S[2]) / 60)
  if (S[1] == "ok") s = E "[32mColeta OK ha " age " min" E "[0m"
  else if (S[1] == "parcial") s = E "[33mColeta parcial ha " age " min" E "[0m"
  else if (S[1] == "aguardando") s = E "[33mSem conexao, aguardando Wi-Fi" E "[0m"
  else s = E "[1;31mErro na coleta: " substr(st, length(S[1] S[2]) + 3) E "[0m"
  at(10, 3, pad("", 95))
  at(10, 3, E "[36mDados: Intelbras Solar" E "[0m  |  " s "  |  atualiza a cada " int(FI / 60) " min")
  at(11, 3, E "[34m" rep("-", 95) E "[0m")

  # ---------- grafico por hora (05h-18h) ----------
  step = int(nominal / 12 / 100 + 0.999) / 10
  at(12, 3, E "[1;33mPRODUCAO POR HORA (kW, media)" E "[0m")
  at(12, 48, blk(42, 2) sprintf(" <%.1f  ", step * 4) blk(43, 2) sprintf(" %.1f-%.1f  ", step * 4, step * 8) blk(41, 2) sprintf(" >%.1f  ", step * 8) E "[34m: ontem" E "[0m")
  cur = hh - 5
  for (k = 12; k >= 1; k--) {
    r = 13 + (12 - k)
    lbl = (k % 2 == 0) ? sprintf("%3.1f |", k * step) : "    |"
    at(r, 2, lbl)
    if (k <= 4) hc = 42; else if (k <= 8) hc = 43; else hc = 41
    for (i = 0; i < 14; i++) {
      h = i + 5; c = 9 + i * 6; s = sp(5)
      if (i <= cur && HC[h] > 0) {
        if (HS[h] / HC[h] / 1000 >= k * step - step / 2) s = blk(hc, 5)
      } else if (i > cur && YC[h] > 0) {
        if (YS[h] / YC[h] / 1000 >= k * step - step / 2) s = E "[34m:::::" E "[0m"
      }
      at(r, c, s)
    }
  }
  at(25, 2, "    +" rep("-", 86))
  for (i = 0; i < 14; i++) {
    s = sprintf("%02dh", i + 5)
    if (i == cur) s = E "[43;1;37m" s E "[0m"
    at(26, 10 + i * 6, s)
  }
  at(27, 3, E "[34m" rep("-", 95) E "[0m")

  # ---------- strings FV ----------
  at(28, 3, E "[1;33mSTRINGS FV / SAIDA CA" E "[0m")
  at(29, 3, E "[37m         Tensao    Corrente   Potencia" E "[0m")
  for (i = 1; i <= 2; i++) {
    v = num(jget(hist, "vpv" i)); a = num(jget(hist, "ipv" i)); w = num(jget(hist, "ppv" i))
    s = (w > 0 && stat == "1") ? E "[1;32m[ OK ]" E "[0m" : E "[90m[ -- ]" E "[0m"
    at(29 + i, 3, sprintf("PV%d     %6.1f V  %6.1f A  %7.1f W   ", i, v, a, w) s)
  }
  at(32, 3, sprintf("CA      %6.1f V  %6.1f A  %7.1f W", num(jget(hist, "vac1")), num(jget(hist, "iac1")), num(jget(hist, "pac"))))
  at(34, 3, pad(sprintf("Falha %s   Alerta %s   Total inversor %.1f kWh", jget(hist, "faultType"), jget(hist, "warnCode"), num(jget(hist, "eacTotal"))), 52))

  # ---------- ultimos 7 dias ----------
  at(28, 56, E "[1;33mULTIMOS 7 DIAS (kWh)" E "[0m")
  n = 0; wmax = 1
  while ((getline l < (D "/days")) > 0) {
    split(l, X, " "); n++
    dd = X[2] + 0
    WL[n] = (n == 7) ? "Hoje" : (PT[X[1]] != "" ? PT[X[1]] : X[1])
    if (n == 7) WV[n] = eday
    else if (X[3] == "cur") WV[n] = num(M[dd])
    else WV[n] = num(MP[dd])
    if (WV[n] > wmax) wmax = WV[n]
  }
  close(D "/days")
  for (i = 1; i <= n; i++) {
    w = int(WV[i] / wmax * 30 + 0.5)
    at(28 + i, 56, sprintf("%-4s %4.1f ", WL[i], WV[i]) blk((i == 7) ? 43 : 46, w) sp(30 - w))
  }

  # ---------- rodape ----------
  s = sprintf(" Rendimento hoje: %s %.2f   |   Rendimento total: %s %.1f   |   Energia total: %.2f MWh",
              money, mtoday, money, mtot, etot / 1000)
  at(37, 1, E "[46;30m" sprintf("%-99s", s) E "[0m")
}' > "$T"
}

clear_screen() { printf '%s[?25l%s[2J' "$E" "$E" > "$T"; }

# Desloca a imagem SCREEN_YOFFSET px para baixo (padrao 8) no hardware de video,
# tirando a 1a linha de tras da moldura e eliminando a margem inferior
# (37 linhas x 16 px = 592 de 600 px). Especifico do Colibri VF61 / DCU (fsl-dcu-drm):
# o plano primario e a camada 63 -> registradores CTRLDESCL63_1 (altura/largura)
# e CTRLDESCL63_2 (posicao Y/X). So escreve se o driver tiver restaurado os valores.
LAYER_SIZE=0x400591C0
LAYER_POS=0x400591C4
fix_layer() {
  y=${SCREEN_YOFFSET:-8}
  [ "$y" -gt 0 ] 2>/dev/null || return 0
  command -v devmem2 >/dev/null || return 0
  cur=$(devmem2 $LAYER_POS w 2>/dev/null | awk -F': ' '/Read at/{print $2}')
  [ -n "$cur" ] && [ $((cur)) -eq $((y << 16)) ] && return 0
  devmem2 $LAYER_SIZE w $(( ((600 - y) << 16) | 800 )) >/dev/null 2>&1
  devmem2 $LAYER_POS  w $(( y << 16 )) >/dev/null 2>&1
}

BASE=http://solar-monitoramento.intelbras.com.br
# Testa se o servidor responde (rede/Wi-Fi conectada e DNS funcionando)
net_ok() { curl -s -m 5 -I -o /dev/null "$BASE/"; }

if [ "$1" = "run" ]; then
  last=0; waiting=0; waitstart=$(date +%s)
  mkdir -p "$DATA"
  fix_layer
  clear_screen
  while :; do
    n=$(date +%s)
    if [ $((n - last)) -ge "${FETCH_INTERVAL:-300}" ]; then
      # Sem conexao (ex.: Wi-Fi ainda associando no boot): espera sem tentar logar
      if ! net_ok; then
        [ "$waiting" = 1 ] || { echo "sem conexao com o servidor, aguardando rede"; waiting=1; }
        echo "aguardando $n conexao com a rede (Wi-Fi)" > "$DATA/status"
        render
        sleep 3
        continue
      fi
      [ "$waiting" = 1 ] && { echo "rede disponivel apos $(( $(date +%s) - waitstart ))s"; waiting=0; }
      sh "$DIR/solar_fetch.sh"
      last=$n
      # em caso de falha (ex.: rede ainda subindo no boot), tenta de novo em ~1 min
      grep -q '^ok ' "$DATA/status" 2>/dev/null || last=$((n - ${FETCH_INTERVAL:-300} + 60))
      clear_screen
    fi
    fix_layer
    render
    sleep "${RENDER_INTERVAL:-30}"
  done
else
  fix_layer
  clear_screen
  render
fi
