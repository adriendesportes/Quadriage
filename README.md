<div align="center">

<img src="docs/icone.png" width="128" alt="Icône de Quadriage : une feuille quadrillée dont le quart haut droit est rempli">

# Quadriage

**Rangez vos fenêtres en les déposant sur une case.**

Une app de barre des menus pour macOS 14 et suivants.

[Installer](#installer) · [Utiliser](#utiliser) · [Vos quadrillages](#vos-quadrillages) · [Développer](#développer)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/glisser-sombre.png">
  <img src="docs/glisser-clair.png" width="820" alt="Une fenêtre glissée sur la case haut droite du quadrillage Quarts ; un aperçu bleu montre sa future place à l’écran">
</picture>

</div>

Déplacez une fenêtre : vos quadrillages apparaissent en miniature. Survolez une case pour voir la place qu'elle représente à l'écran, puis lâchez. La fenêtre s'y met, à la bonne taille.

## Ce que fait Quadriage

- **Des zones à votre mesure.** Sept quadrillages dès le départ : moitiés, quarts, deux tiers, six cases, centre large… Modifiez-les et ajoutez-en autant que vous voulez.
- **Tout ranger d'un coup.** Les fenêtres de l'écran se répartissent en mosaïque ou dans le quadrillage de votre choix.
- **Des dispositions enregistrées.** Retenez la place de toutes vos fenêtres et rappelez-la en un clic. Les apps fermées sont rouvertes.
- **Tout au clavier.** Un raccourci affiche les zones, une touche place la fenêtre active.
- **Rien d'irréversible.** Le dernier rangement s'annule, et une fenêtre sortie de sa zone reprend sa taille d'origine.
- **Plusieurs écrans.** Les zones suivent le pointeur d'un écran à l'autre.

Vous pouvez aussi régler l'espace entre les fenêtres, ignorer certaines apps, n'afficher les zones qu'avec ⌥ Option et ouvrir Quadriage au démarrage du Mac.

## Installer

Il faut les outils en ligne de commande d'Apple (`xcode-select --install`). Xcode n'est pas nécessaire.

```bash
git clone https://github.com/adriendesportes/Quadriage.git
cd Quadriage
./scripts/build.sh --install
```

Le script compile l'app, la copie dans `/Applications` et l'ouvre.

**Au premier lancement**, cliquez sur « Autoriser… » et activez Quadriage dans Réglages Système > Confidentialité et sécurité > Accessibilité. macOS l'exige pour qu'une app puisse déplacer les fenêtres des autres.

> [!NOTE]
> Sans certificat de développeur Apple, cette autorisation est à redonner après chaque recompilation. Si vous avez un certificat, indiquez-le : `SIGN_IDENTITY="…" ./scripts/build.sh --install`

## Utiliser

### À la souris

| Pendant le glisser | Effet |
| --- | --- |
| Lâcher sur une case | Place la fenêtre et la redimensionne |
| Maintenir <kbd>⇧</kbd> | Couvre plusieurs cases du même quadrillage |
| <kbd>Échap</kbd> | Masque les zones |

### Au clavier

| Raccourci | Effet |
| --- | --- |
| <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>G</kbd> | Affiche les zones pour placer la fenêtre active |
| <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>R</kbd> | Range toutes les fenêtres de l'écran en mosaïque |
| <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>↩</kbd> | Remplit l'écran |
| <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>→</kbd> | Envoie la fenêtre sur l'écran suivant |
| <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>Z</kbd> | Annule le dernier rangement |

Ces raccourcis se changent dans les réglages. Avec <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>G</kbd>, chaque case porte sa touche :

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/clavier-sombre.png">
  <img src="docs/clavier-clair.png" alt="Les neuf modèles de quadrillage, avec un chiffre ou une lettre dans chaque case">
</picture>

## Vos quadrillages

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/editeur-sombre.png">
  <img src="docs/editeur-clair.png" width="780" alt="L’éditeur : la liste des quadrillages à gauche, les zones et leurs proportions à droite">
</picture>

Partez d'un quadrillage vierge ou de l'un des neuf modèles, jusqu'à huit colonnes et huit lignes :

- tirez une séparation pour changer les proportions ;
- glissez sur plusieurs cases pour les fusionner ;
- cliquez sur une zone fusionnée pour la diviser.

Décochez un quadrillage pour le garder sans l'afficher pendant le glisser.

## Questions fréquentes

**Les suggestions de macOS apparaissent aussi près des bords.**
Désactivez-les dans Réglages Système > Bureau et Dock > Fenêtres.

**Une fenêtre reste plus grande que sa zone.**
Certaines apps imposent une taille minimale. Quadriage l'aligne alors sur le bord de l'écran pour qu'elle ne déborde pas.

**Pourquoi pas sur l'App Store ?**
Ses règles d'isolation empêchent une app de déplacer les fenêtres des autres.

**Quadriage envoie-t-elle des données ?**
Non. L'app ne se connecte pas à Internet et garde ses réglages sur votre Mac.

## Développer

| Emplacement | Contenu |
| --- | --- |
| `Sources/QuadriageCore` | Quadrillages et calculs de placement, sans interface |
| `Sources/Quadriage` | L'app, en AppKit et SwiftUI |
| `Tests` | Les tests des quadrillages et des calculs |
| `scripts` | Compilation, tests et dessin de l'icône |

```bash
./scripts/test.sh
```

Les images de cette page viennent de l'app elle-même :

```bash
swift build && .build/debug/Quadriage --snapshots images
```

## Licence

[MIT](LICENSE) : vous pouvez utiliser, modifier et redistribuer Quadriage, en conservant la mention de l'auteur.
