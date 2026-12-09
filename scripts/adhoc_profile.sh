#!/usr/bin/env bash
# Ad Hoc kurulum için: iPhone'u Apple Developer'a kaydeder, kayıtlı tüm iOS cihazlarını
# içeren yeni bir Ad Hoc profili oluşturur ve onu derleme makinesine kurar.
# Profil $HOME/adhoc_profiles içine kaydedilir; codemagic.yaml use-profiles'a yalnızca onu verir.
#
# Kimlik bilgileri Codemagic'in "Ritim ASC" entegrasyonundan ortam değişkeni olarak gelir
# (APP_STORE_CONNECT_ISSUER_ID / _KEY_IDENTIFIER / _PRIVATE_KEY).
set -euo pipefail

BUNDLE=com.michikaan.ozan
UDIDS="${RITIM_UDIDS:?RITIM_UDIDS (boşlukla ayrılmış UDID listesi) tanımlı değil}"

for U in $UDIDS; do
  app-store-connect devices register --name "Kaan iPhone ${U: -4}" --udid "$U" --ignore-registration-errors || true
done

json() { python3 -c "import json,sys; d=json.load(sys.stdin); d=d if isinstance(d,list) else [d]; $1"; }

# Paket kimliği Apple Developer'da yoksa oluştur (ilk derlemede bir kez).
if ! app-store-connect bundle-ids list --bundle-id-identifier "$BUNDLE" --strict-match-identifier --platform IOS --json \
     | python3 -c "import json,sys; d=json.load(sys.stdin); sys.exit(0 if d else 1)"; then
  app-store-connect bundle-ids create "$BUNDLE" --name "Ozan" --platform IOS
fi

BUNDLE_RES=$(app-store-connect bundle-ids list --bundle-id-identifier "$BUNDLE" --strict-match-identifier --platform IOS --json \
  | json "print(d[0]['id'])")
CERTS=$(app-store-connect certificates list --type DISTRIBUTION IOS_DISTRIBUTION --json \
  | json "print(' '.join(c['id'] for c in d))")
DEVICES=$(app-store-connect devices list --platform IOS --status ENABLED --json \
  | json "print(' '.join(x['id'] for x in d))")
echo "Bundle: $BUNDLE_RES"; echo "Sertifikalar: $CERTS"; echo "Cihazlar: $DEVICES"
test -n "$CERTS" && test -n "$DEVICES"

PROFILES_DIR="$HOME/adhoc_profiles"
mkdir -p "$PROFILES_DIR"

app-store-connect profiles create "$BUNDLE_RES" \
  --type IOS_APP_ADHOC \
  --name "Ozan AdHoc $(date -u +%y%m%d%H%M)" \
  --certificate-ids $CERTS \
  --device-ids $DEVICES \
  --profiles-dir "$PROFILES_DIR" \
  --save

ls -la "$PROFILES_DIR"

# Xcode profili yalnızca kendi klasörlerinde arar: UUID adıyla iki klasöre de kur.
for P in "$PROFILES_DIR"/*.mobileprovision; do
  UUID=$(security cms -D -i "$P" | plutil -extract UUID raw -o - -)
  for D in "$HOME/Library/MobileDevice/Provisioning Profiles" "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"; do
    mkdir -p "$D"; cp "$P" "$D/$UUID.mobileprovision"
  done
  echo "Kuruldu: $UUID"
done
