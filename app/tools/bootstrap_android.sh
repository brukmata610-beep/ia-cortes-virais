#!/usr/bin/env bash
# Gera a pasta android/ com o Flutter (se ainda não existir)
# e aplica os ajustes do projeto. Pode ser executado várias vezes.
set -euo pipefail

APP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$APP_DIR"

if [ ! -d android ]; then
  echo ">> Gerando a pasta android/ com o Flutter..."
  BACKUP="$(mktemp -d)"
  cp -R lib test pubspec.yaml analysis_options.yaml "$BACKUP"/

  flutter create --platforms=android \
    --org br.com.iacortesvirais \
    --project-name ia_cortes_virais .

  # O flutter create cria arquivos de exemplo: restaura os nossos.
  rm -rf lib test
  cp -R "$BACKUP"/lib "$BACKUP"/test .
  cp "$BACKUP"/pubspec.yaml "$BACKUP"/analysis_options.yaml .
  rm -rf "$BACKUP"
fi

MANIFEST="android/app/src/main/AndroidManifest.xml"

# Permissão de internet (o Flutter só a inclui nos builds de debug).
if ! grep -q 'android.permission.INTERNET' "$MANIFEST"; then
  sed -i.bak 's#<manifest[^>]*>#&<uses-permission android:name="android.permission.INTERNET"/>#' "$MANIFEST"
  rm -f "$MANIFEST.bak"
fi

# Nome do app na tela do celular.
sed -i.bak 's#android:label="ia_cortes_virais"#android:label="IA Cortes Virais"#' "$MANIFEST"
rm -f "$MANIFEST.bak"

if ! grep -q 'android.permission.INTERNET' "$MANIFEST"; then
  echo "ERRO: não foi possível liberar a permissão de internet no AndroidManifest." >&2
  exit 1
fi

# Somente no build de debug: permite falar com um servidor de teste em http.
# O APK de produção (release) continua exigindo https.
cat > android/app/src/debug/AndroidManifest.xml <<'EOF'
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
    <uses-permission android:name="android.permission.INTERNET"/>
    <application android:usesCleartextTraffic="true"/>
</manifest>
EOF

flutter pub get
echo ">> Pronto."
