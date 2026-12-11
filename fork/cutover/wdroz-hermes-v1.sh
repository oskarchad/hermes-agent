#!/bin/bash
# Cutover Hermesa na wydanie z forka (v1.0.2 + nasze porty). Uruchamia WYLACZNIE operator (Oskar).
#
#   wdroz-hermes-v1.sh <pelne-40-znakowe-SHA>                     -> tylko plan, nic nie zmienia
#   wdroz-hermes-v1.sh <SHA> --zgoda "<kto, kiedy, zgloszenie>" [--przerwij-robotnikow]
#
# Przed uruchomieniem skopiuj skrypt POZA checkout (checkout zostanie podmieniony):
#   git -C ~/.hermes/hermes-agent fetch fork main
#   git -C ~/.hermes/hermes-agent show <SHA>:fork/cutover/wdroz-hermes-v1.sh > ~/.hermes/scripts/wdroz-hermes-v1.sh
#   bash ~/.hermes/scripts/wdroz-hermes-v1.sh <SHA>
#
# Co robi (ADR 0005): stop uslug i robotnikow -> kopie baz przy zerze uchwytow -> checkout SHA ->
# zaleznosci natywnym ogonem `hermes update` (hermes_cli.venv_sync + source_completion --finish-update)
# -> config migrate (52->57) i delta configow (deny globy, dashboard.sessions: legacy, bez
# cron.delivery_routes) dla 15 configow -> pauza flota-dziennie -> honcho z katalogu dla otto ->
# start -> dowod, ze kazdy proces wstal po podmianie z nowego srodowiska.
# Jesli cokolwiek po podmianie padnie: AUTOMATYCZNY ROLLBACK (kod, srodowisko, bazy, configi).
set -u
export XDG_RUNTIME_DIR=/run/user/$(id -u); export PATH=/home/hermes/.local/bin:$PATH
H=/home/hermes/.hermes; A=$H/hermes-agent; T=$(date +%Y%m%d-%H%M%S); B=$H/backups/przed-v1-$T
CEL="${1:-}"; ZGODA=""; PRZERWIJ=0; shift || true
while [ $# -gt 0 ]; do case "$1" in
  --zgoda) ZGODA="${2:-}"; shift 2;; --przerwij-robotnikow) PRZERWIJ=1; shift;; *) echo "nieznany argument: $1"; exit 2;; esac; done
FLOTA_JOB=df268b70715f       # root cron flota-dziennie: tylko pauza (Oskar, Discord 1580958978853306379)
log(){ echo "[$(date +%H:%M:%S)] $*"; }
uchwyty(){ find /proc/[0-9]*/fd -lname "*/.hermes/*.db*" 2>/dev/null | wc -l; }
robotnicy(){ systemctl --user list-units "hermes-worker-kanban-*.scope" --no-legend --plain 2>/dev/null | awk '{print $1}'; }
sp_of(){ local p; p=$(systemctl --user show -p MainPID --value "$1"); grep -oE "/home/hermes/[^ ]*site-packages" /proc/$p/maps 2>/dev/null | sort -u | head -1; }
pyboot(){ sed -n 's/^exec \([^ ]*\) .*/\1/p' "$A/.hermes/bin/hermes" | head -1; }
HOMES(){ echo "$H"; for p in "$H"/profiles/*/; do [ -f "$p/config.yaml" ] && echo "${p%/}"; done; }
# Bazy, ktore runtime Hermesa otwiera i migruje (schemat tylko w przod). Archiwa/diagnostyka pominiete.
BAZY(){ find "$H" -maxdepth 4 -name '*.db' -not -path '*/hermes-agent/*' -not -path '*/installs/*' \
  -not -path '*/checkpoints/*' -not -path '*/backups/*' -not -path '*/diagnostics/*' -not -path '*/incidents/*' \
  -not -path '*/state-snapshots/*' -not -path '*/software-rollout-*' -not -path '*/deployment-receipts/*' \
  -not -path '*/product-research-antigravity/*' -not -path '*/state-recovery/*' -not -name '*odzysk*' 2>/dev/null; }

log "PLAN: produkcja $(git -C $A log --oneline -1 | cut -c1-70)"
[ -z "$CEL" ] && { log "brak celu, koncze na planie"; exit 0; }
[[ "$CEL" =~ ^[0-9a-f]{40}$ ]] || { log "STOP: cel musi byc pelnym 40-znakowym SHA"; exit 1; }
git -C $A fetch -q fork main || { log "STOP: fetch fork main nie powiodl sie"; exit 1; }
[ "$(git -C $A rev-parse --verify -q "$CEL^{commit}")" = "$CEL" ] || { log "STOP: $CEL nie istnieje w repo"; exit 1; }
git -C $A merge-base --is-ancestor "$CEL" fork/main || { log "STOP: $CEL nie jest na fork/main (ADR 0004: wydajemy tylko z main forka)"; exit 1; }
[ -z "$(git -C $A status --porcelain --untracked-files=no)" ] || { log "STOP: checkout produkcyjny ma lokalne zmiany"; exit 1; }
log "PLAN: cel $(git -C $A log --oneline -1 "$CEL" | cut -c1-70)"
R=$(robotnicy | wc -l)
if [ "$R" -gt 0 ]; then
  log "PLAN: dzialajacy robotnicy Kanban: $R (zostana przerwani; dyspozytor ponowi ich karty po starcie):"
  robotnicy | sed 's/^/     /'
  [ "$PRZERWIJ" = 1 ] || { log "brak --przerwij-robotnikow: to tylko plan. Poczekaj na pusta tablice albo dodaj flage."; exit 0; }
fi
[ -z "$ZGODA" ] && { log "brak --zgoda \"<kto, kiedy, zgloszenie>\": to tylko plan, nic nie zmieniam"; exit 0; }

mkdir -p "$B"; exec > >(tee -a "$B/wdrozenie.log") 2>&1
log "ZGODA OPERATORA: $ZGODA   kopie i log: $B"
mkdir -p $H/zdrowie; echo "wdrozenie $(date -Iseconds)" > $H/zdrowie/cisza.txt   # cisza straznika zdrowia
STARY=$(git -C $A rev-parse HEAD); git -C $A tag -f przed-v1-$T "$STARY" >/dev/null
SP_STARY=$(sp_of hermes-gateway.service)
log "1/8 tag przed-v1-$T = $STARY; srodowisko bramy: ${SP_STARY:-?}"

wstan(){ systemctl --user start hermes-db-pin hermes-dashboard hermes-webui hermes-gateway; xargs -a "$B/timery.txt" systemctl --user start 2>/dev/null; rm -f $H/zdrowie/cisza.txt; }
log "2/8 zamrazam harmonogramy"
systemctl --user list-units "*.timer" --no-legend --plain | awk '{print $1}' | grep -vE "launchpadlib|hermes-split-guard|hermes-db-watch" > "$B/timery.txt"
xargs -a "$B/timery.txt" systemctl --user stop 2>/dev/null

log "3/8 stop: brama (dyspozytor) PIERWSZA, robotnicy, dashboard, webui, kotwica"
timeout 600 hermes gateway stop >/dev/null 2>&1; systemctl --user stop hermes-gateway.service 2>/dev/null
for s in $(robotnicy); do systemctl --user stop "$s" 2>/dev/null; done
systemctl --user stop hermes-dashboard.service hermes-webui.service hermes-db-pin.service 2>/dev/null
for i in $(seq 1 30); do [ "$(uchwyty)" -eq 0 ] && break; sleep 2; done
if [ "$(uchwyty)" -ne 0 ]; then log "STOP: ktos nadal trzyma bazy ($(uchwyty)), NIE podmieniam kodu"; wstan; exit 1; fi

log "4/8 kopie przy zerze uchwytow: bazy (sqlite .backup + quick_check), configi, cron, honcho otto"
ZLE=0; : > "$B/bazy.lst"
while read -r src; do
  dst="$B/bazy/${src#$H/}"; mkdir -p "$(dirname "$dst")"
  if sqlite3 "file:$src?mode=ro" ".backup '$dst'" && [ "$(sqlite3 -readonly "$dst" 'pragma quick_check' 2>&1 | head -1)" = ok ]; then
    echo "$src" >> "$B/bazy.lst"; else log "   BLAD kopii: $src"; ZLE=$((ZLE+1)); fi
done < <(BAZY)
for h in $(HOMES); do d="$B/configi/${h#$H}"; mkdir -p "$d"; cp -a "$h/config.yaml" "$d/" || ZLE=$((ZLE+1)); done
cp -a $H/cron/jobs.json "$B/cron-jobs.json" || ZLE=$((ZLE+1))
tar -C $H/profiles/otto -czf "$B/otto-plugins-honcho.tgz" plugins/honcho plugins/.install-metadata.json || ZLE=$((ZLE+1))
log "   baz: $(wc -l < "$B/bazy.lst"), bledow: $ZLE"
if [ "$ZLE" -ne 0 ] || [ ! -s "$B/bazy.lst" ]; then log "STOP: kopia niekompletna, NIE podmieniam kodu"; wstan; exit 1; fi

cofnij(){
  log "ROLLBACK: $1"
  systemctl --user stop hermes-gateway hermes-dashboard hermes-webui hermes-db-pin 2>/dev/null
  for i in $(seq 1 30); do [ "$(uchwyty)" -eq 0 ] && break; sleep 2; done
  git -C $A checkout -q --detach "$STARY"
  (cd $A && "$(pyboot)" -m hermes_cli.venv_sync --project-root $A) || log "   UWAGA: venv_sync starego kodu nie powiodl sie"
  while read -r src; do rm -f "$src-wal" "$src-shm"; cp -a "$B/bazy/${src#$H/}" "$src"; done < "$B/bazy.lst"
  for h in $(HOMES); do cp -a "$B/configi/${h#$H}/config.yaml" "$h/config.yaml"; done
  cp -a "$B/cron-jobs.json" $H/cron/jobs.json
  rm -rf $H/profiles/otto/plugins/honcho; tar -C $H/profiles/otto -xzf "$B/otto-plugins-honcho.tgz"
  wstan
  log "ROLLBACK zakonczony: kod $(git -C $A rev-parse --short=10 HEAD), bazy/configi z $B. WDROZENIE NIEUDANE."
  exit 1
}

log "5/8 podmiana kodu na $CEL + zaleznosci natywnym ogonem hermes update"
git -C $A checkout -q --detach "$CEL" || { log "STOP: checkout padl, kod nietkniety"; wstan; exit 1; }
PODMIANA=$(date +%s); echo "$CEL $PODMIANA" > $H/wdrozenie-stan.txt
(cd $A && "$(pyboot)" -m hermes_cli.venv_sync --project-root $A) || cofnij "venv_sync nowego kodu"
"$(pyboot)" -I $A/hermes_cli/source_completion.py --source $A --finish-update || cofnij "source_completion --finish-update"
V=$(hermes --version 2>&1 | head -1); log "   $V"; [[ "$V" == *"v1.0.2"* ]] || cofnij "hermes --version nie pokazuje v1.0.2"

log "6/8 configi: migrate + check + delta (15 domow), deny globy sprawdzone NATYWNYM matcherem"
for h in $(HOMES); do
  root=""; [ "$h" = "$H" ] && root="--root"
  HERMES_HOME=$h hermes config migrate </dev/null >/dev/null 2>&1 || cofnij "config migrate $h"
  flagi=$(HERMES_HOME=$h hermes --run-module fork.cutover.apply_config_delta "$h" $root) || cofnij "delta configu $h"
  HERMES_HOME=$h hermes --run-module fork.cutover.check_deny_globs "$h" $flagi || cofnij "deny globy $h"
  HERMES_HOME=$h hermes config check 2>&1 | grep -q "Config version: 57" || cofnij "config check $h"
done
HERMES_HOME=$H hermes cron pause $FLOTA_JOB || cofnij "pauza flota-dziennie"

log "7/8 honcho otto: wersja z katalogu (ustawienia w profiles/otto/honcho.json zostaja)"
HERMES_HOME=$H/profiles/otto hermes plugins install honcho --force --yes-deps --enable </dev/null || cofnij "instalacja honcho z katalogu"
grep -q "provider: honcho" $H/profiles/otto/config.yaml || cofnij "otto stracil memory.provider: honcho"

log "8/8 start RAZEM i dowod: kazdy proces po podmianie, jedno nowe srodowisko, brak bledow importu"
for u in hermes-db-pin hermes-dashboard hermes-webui hermes-gateway; do systemctl --user start $u.service; done
sleep 45
NIE=0; SP_NOWY=$(sp_of hermes-gateway.service)
for u in hermes-dashboard hermes-webui hermes-gateway; do
  P=$(systemctl --user show -p MainPID --value $u.service); ST=$(stat -c %Y /proc/$P 2>/dev/null || echo 0); SP=$(sp_of $u.service)
  if [ "$(systemctl --user is-active $u.service)" = active ] && [ "$P" -gt 0 ] && [ "$ST" -ge "$PODMIANA" ] && [ -n "$SP" ] && [ "$SP" = "$SP_NOWY" ]; then
    log "   $u pid $P: start $(date -d @$ST +%H:%M:%S) PO podmianie, $SP"
  else log "   $u pid $P: NIE potwierdzone (aktywny=$(systemctl --user is-active $u.service), srodowisko ${SP:-brak})"; NIE=$((NIE+1)); fi
done
[ "$SP_NOWY" != "$SP_STARY" ] || { log "   srodowisko bramy sie nie zmienilo ($SP_NOWY): zaleznosci v1.0.2 nie zostaly wybrane"; NIE=$((NIE+1)); }
B_ERR=$(journalctl --user -u hermes-gateway --since "@$PODMIANA" --no-pager -o cat | grep -cE "ImportError|ModuleNotFoundError|Traceback")
log "   bledy importu/tracebacki bramy od podmiany: $B_ERR"; [ "$B_ERR" -eq 0 ] || NIE=$((NIE+1))
[ "$NIE" -eq 0 ] || cofnij "$NIE kontroli po starcie nie przeszlo"
xargs -a "$B/timery.txt" systemctl --user start 2>/dev/null
rm -f $H/zdrowie/cisza.txt; /home/hermes/.local/bin/hermes-straznik-zdrowia >/dev/null 2>&1 || true
log "WYNIK: wdrozone $CEL; HEAD $(git -C $A rev-parse --short=10 HEAD); srodowisko $SP_NOWY"
log "Recznie (operator): napisz do Otta na Discordzie i sprawdz odpowiedz; dashboard i WebUI z telefonu (Tailscale :8787)."
log "COFNIECIE pozniej: git -C $A checkout --detach przed-v1-$T + bazy/configi z $B (patrz funkcja cofnij w tym skrypcie)."
