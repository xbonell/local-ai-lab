#!/usr/bin/env bash
# Apply config/profiles/<name>.env to .env: replaces only the keys the profile
# sets; everything else (API key, ports, custom values) is preserved.
source "$(dirname "$0")/lib.sh"
name=${1:?usage: profile.sh <name>  (see config/profiles/)}
f="config/profiles/${name%.env}.env"; [[ -f "$f" ]] || die "no profile $f"
[[ -f .env ]] || die ".env missing — run make setup"
cp .env .env.bak && chmod 600 .env.bak
while IFS='=' read -r k v; do
  [[ "$k" =~ ^[A-Z_]+$ ]] || continue
  [[ "$v" == *" "* && "$v" != \"*\" ]] && v="\"$v\""   # .env is also sourced by bash
  if grep -q "^$k=" .env; then
    awk -v k="$k" -v v="$v" 'BEGIN{FS=OFS="="} $1==k{print k "=" v; next} {print}' .env > .env.tmp && mv .env.tmp .env
  else echo "$k=$v" >> .env; fi
done < "$f"
chmod 600 .env
ok "applied $f (backup .env.bak). Restart the engine to use it."
