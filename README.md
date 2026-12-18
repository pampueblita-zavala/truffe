# Truffe

Un petit panneau Mac, collé au bord gauche de l'écran, qui montre où en sont mes sessions Claude Code. Quand un agent attend mon accord, Truffe, un chien en pixel art, traverse l'écran avec une bulle. Je peux accepter ou refuser directement depuis la bulle, sans ouvrir Claude.

Version 1, construite le 7 décembre 2026 avec Claude Code, pour mon propre usage.

## Pourquoi

Je fais tourner plusieurs agents en parallèle : veille d'offres, préparation de dossiers, projets de code. Ils restaient bloqués sur une demande d'autorisation pendant des heures sans que je le voie. Je ne voulais ni son ni notification de plus, juste un endroit où regarder.

## Ce qu'il montre

Les sessions sont rangées par ce qu'elles attendent de moi :

- **Bloqué** : un agent attend mon accord
- **À toi de répondre** : une question ou un plan à valider
- **À relire** : terminé, à regarder
- **À reprendre** : une session que j'ai choisi de relancer
- **L'agent travaille** : rien à faire
- **Pas ouvertes depuis 24 h** : on relance ou on clôt ?

Un clic ouvre la session. Faire tourner le panneau ne coûte aucun token : il lit des fichiers locaux, il n'appelle aucun modèle.

## Comment ça marche

- `hook.sh` est branché sur les hooks de Claude Code (`PermissionRequest`, `PostToolUse`, `Stop`…). Il écrit chaque événement dans `~/.claude/truffe/`.
- Pour une demande d'autorisation, il attend la réponse du panneau, 60 secondes au plus, et seulement si le panneau tourne. Il ne décide jamais seul : sans clic, Claude Code pose la question comme d'habitude.
- L'app SwiftUI (`main.swift`, `Store.swift`, `PanelView.swift`, `Dog.swift`) lit ces fichiers et affiche le panneau.

## Installer

macOS 14 ou plus, puce Apple, outils en ligne de commande Xcode.

```bash
./build.sh
```

Le script compile l'app dans `~/Applications/Truffe.app` et copie `hook.sh` dans `~/.claude/truffe/`. Il faut ensuite déclarer le hook dans `~/.claude/settings.json` pour chaque événement, par exemple :

```json
"PermissionRequest": [
  { "matcher": "*", "hooks": [ { "type": "command", "command": "~/.claude/truffe/hook.sh PermissionRequest", "timeout": 75 } ] }
]
```

Faites une copie de votre `settings.json` avant de le modifier.

## Pas encore fait

- Lancement automatique à l'ouverture de session
- V2 : afficher l'agenda Google
- V3 : afficher les mails, perso et pro
