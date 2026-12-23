# Quadriage

App de barre des menus pour macOS 14 et suivants. Quand vous déplacez une fenêtre, vos quadrillages apparaissent en miniature. Déposez la fenêtre sur une case : elle prend la place correspondante à l'écran.

## Installer

```bash
./scripts/build.sh --install
```

Le script compile l'app, la copie dans `/Applications` et l'ouvre. Il suffit d'avoir les outils en ligne de commande d'Apple, sans Xcode.

Au premier lancement, autorisez Quadriage dans Réglages Système > Confidentialité et sécurité > Accessibilité. macOS l'exige pour qu'une app puisse déplacer les fenêtres des autres.

Sans certificat de développeur, cette autorisation est à redonner après chaque recompilation. Pour l'éviter, signez avec un certificat : `SIGN_IDENTITY="…" ./scripts/build.sh --install`.

## Utiliser

| Geste | Effet |
| --- | --- |
| Glisser une fenêtre sur une case | La place et la redimensionne |
| ⇧ pendant le glisser | Couvre plusieurs cases du même quadrillage |
| Échap pendant le glisser | Masque les zones |
| ⌃⌥G | Place la fenêtre active d'une touche ou d'un clic |
| ⌃⌥R | Range toutes les fenêtres de l'écran en mosaïque |
| ⌃⌥↩ | Remplit l'écran |
| ⌃⌥→ | Envoie la fenêtre sur l'écran suivant |
| ⌃⌥Z | Annule le dernier rangement |

Les raccourcis se changent dans les réglages.

Si les suggestions de macOS gênent près des bords, désactivez-les dans Réglages Système > Bureau et Dock > Fenêtres.

## Développer

- `Sources/QuadriageCore` : quadrillages et calculs de placement, sans interface.
- `Sources/Quadriage` : l'app (AppKit et SwiftUI).
- `./scripts/test.sh` : les tests.
- `.build/debug/Quadriage --snapshots <dossier>` : images de l'interface.

L'app n'est pas compatible avec l'App Store : le bac à sable interdit de déplacer les fenêtres d'autres apps.
