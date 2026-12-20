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

# Plugins de terceiros (como o seletor de arquivos) às vezes foram compilados
# com um Android mais antigo do que o Flutter atual exige. Aqui subimos o
# compileSdk de todos os plugins para 36 (o app principal não é alterado).
ROOT_GRADLE="android/build.gradle.kts"
if [ -f "$ROOT_GRADLE" ] && ! grep -q 'IA-CORTES-COMPILE-SDK' "$ROOT_GRADLE"; then
  cat >> "$ROOT_GRADLE" <<'EOF'

// IA-CORTES-COMPILE-SDK: sobe o compileSdk dos plugins para 36.
val minCompileSdk = 36

fun raiseCompileSdk(target: Any): Boolean {
    val intTypes = listOf(Int::class.javaPrimitiveType!!, Int::class.javaObjectType)
    for (method in listOf("setCompileSdk", "compileSdkVersion", "setCompileSdkVersion")) {
        for (type in intTypes) {
            try {
                target.javaClass.getMethod(method, type).invoke(target, minCompileSdk)
                return true
            } catch (e: Exception) {
                // tenta a próxima combinação
            }
        }
    }
    return false
}

fun raiseSubprojectCompileSdk(subproject: Project) {
    val androidExtension = subproject.extensions.findByName("android") ?: return
    if (!raiseCompileSdk(androidExtension)) {
        subproject.logger.warn("Nao foi possivel ajustar o compileSdk de " + subproject.name)
    }
}

subprojects {
    if (name != "app") {
        if (state.executed) {
            raiseSubprojectCompileSdk(this)
        } else {
            afterEvaluate { raiseSubprojectCompileSdk(this) }
        }
    }
}
EOF
fi

flutter pub get
echo ">> Pronto."
