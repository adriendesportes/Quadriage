#!/bin/zsh
# Compile Quadriage et assemble build/Quadriage.app.
# --install : la copie aussi dans /Applications et l'ouvre.
set -e
cd "${0:A:h}/.."
app=build/Quadriage.app

swift build -c release
rm -rf $app
mkdir -p $app/Contents/MacOS $app/Contents/Resources
cp "$(swift build -c release --show-bin-path)/Quadriage" $app/Contents/MacOS/
cp Resources/Info.plist $app/Contents/

if [[ ! -f build/AppIcon.icns || scripts/icon.swift -nt build/AppIcon.icns ]]; then
  swift scripts/icon.swift build/AppIcon.iconset
  iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi
cp build/AppIcon.icns $app/Contents/Resources/

# Sans certificat de développeur, la signature est locale (« - »).
# Définir SIGN_IDENTITY pour signer avec un vrai certificat.
codesign --force --options runtime --sign "${SIGN_IDENTITY:--}" $app
codesign --verify --strict $app
echo "Assemblée : $app"

if [[ "$1" == --install ]]; then
  target=/Applications/Quadriage.app
  id=app.quadriage.Quadriage
  if [[ -e $target && "$(defaults read $target/Contents/Info CFBundleIdentifier 2>/dev/null)" != $id ]]; then
    echo "$target existe déjà et n'est pas cette app : installation annulée." >&2
    exit 1
  fi
  # $target/… : ne quitte que la copie installée.
  pkill -f "^$target/Contents/MacOS/Quadriage" && sleep 1 || true
  # Avec une signature locale, macOS prend chaque version pour une nouvelle app : l'ancienne
  # autorisation resterait cochée sans effet. On retire celle de Quadriage, à redonner une fois.
  # À faire avant de remplacer l'app, tant que macOS connaît son identifiant.
  [[ -n "$SIGN_IDENTITY" || ! -e $target ]] || tccutil reset Accessibility $id >/dev/null 2>&1 || true
  rm -rf $target
  ditto $app $target
  open $target
  echo "Installée : $target"
fi
