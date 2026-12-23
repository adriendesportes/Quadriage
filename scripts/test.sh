#!/bin/zsh
# Lance les tests. Sans Xcode, le plugin de macros de Swift Testing doit être indiqué à la main.
set -e
cd "${0:A:h}/.."
plugins=/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
flags=()
if [[ "$(xcode-select -p)" == */CommandLineTools && -d $plugins ]]; then
  flags=(-Xswiftc -plugin-path -Xswiftc $plugins)
fi
# Dossier de build à part, pour ne pas invalider celui de l'app.
swift test --parallel --scratch-path .build/tests $flags "$@"
