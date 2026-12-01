<p align="center">
  <img src="assets/logo.svg" width="112" height="112" alt="">
</p>

<h1 align="center">ccm</h1>

<p align="center">
  Changer de compte Claude Code sans se reconnecter, en gardant les mêmes conversations.
</p>

<p align="center">
  <img src="assets/demo.svg" width="760" alt="ccm add pro, puis ccm list qui affiche trois comptes avec leur email et leur usage de la session et de la semaine, puis ccm pro -c">
</p>

```sh
curl -fsSL https://raw.githubusercontent.com/freezer71/ccm/main/install.sh | zsh
```

macOS, avec Claude Code déjà installé. Détails dans [INSTALL.md](INSTALL.md).

```sh
ccm add pro          # une fois par compte
ccm pro              # 1er lancement : connexion, puis plus jamais
ccm pro -c           # reprend la dernière conversation du dossier, sur le compte « pro »
ccm perso --resume   # toute option après le nom est passée à claude
ccm p                # quelques lettres suffisent : le compte le plus précis
ccm                  # relance le dernier compte utilisé (ccm -c aussi)
ccm list             # nom, email, usage session (5 h) et semaine
ccm rename pro boulot
ccm rm boulot        # supprime le compte et sa connexion, pas les conversations
ccm update           # met ccm à jour
```

`main` est votre `~/.claude` habituel, déjà connecté.

Un nom incomplet désigne, sans tenir compte de la casse, le compte le plus précis : nom
exact, puis début du nom, puis morceau du nom, puis lettres dans l'ordre (`kl` pour
`kouma-labs`). À précision égale, le nom le plus court l'emporte. `ccm` indique le compte
choisi quand ce n'est pas le nom tapé. Les commandes (`list`, `rm`…) gardent la priorité,
et `rm` et `rename` demandent le nom exact.

Sans nom, ou avec seulement des options, `ccm` relance le dernier compte utilisé (`main`
au départ). L'aide est dans `ccm help`.

## Fonctionnement

Chaque compte a son propre dossier de configuration (`~/.ccm/accounts/<id>`), passé à
Claude Code par `CLAUDE_CONFIG_DIR`. Claude Code range alors sa connexion dans une entrée
du trousseau macOS propre à ce dossier : plusieurs comptes restent connectés en même
temps, et peuvent tourner dans des terminaux différents.

Dans chaque dossier, des liens pointent vers `~/.claude` pour ce qui est partagé :
`projects` (les conversations), `history.jsonl`, `CLAUDE.md`, `settings.json`,
`plugins`, `skills`, `commands`, `hooks`, `agents`, `output-styles`, `file-history`,
`todos`, `keybindings.json`.

Claude Code demande l'autorisation avant d'écrire à travers un de ces liens, même en mode
auto, et aucune règle de permission ne l'en dispense. Deux conséquences :

- **Mémoire** : `ccm` passe à Claude Code le vrai chemin du dossier mémoire du projet
  (`--settings '{"autoMemoryDirectory": "~/.claude/projects/…/memory"}'`), calculé comme
  lui : racine du dépôt Git principal, ou dossier courant hors Git. Si le chemin contient
  des caractères non ASCII ou dépasse 200 caractères une fois converti, `ccm` laisse
  Claude Code faire, et il demandera l'autorisation. Si vous passez votre propre
  `--settings`, `ccm` n'ajoute rien.
- **Plans** : `plans` n'est pas partagé, chaque compte a le sien.

Les noms sont des liens dans `~/.ccm/profiles/` : renommer ne change pas le dossier,
donc pas la connexion.

## Pop-up « New MCP server found in this project » à chaque session

Dans un dossier qui n'est pas un dépôt Git, Claude Code redemande à chaque session
d'accepter les serveurs MCP du `.mcp.json`, sur tous les comptes. Ça n'a rien à voir
avec `ccm`, ça arrive aussi sans lui.

Votre choix est rangé dans `.claude/settings.local.json`, dans le projet. Hors Git, Claude
Code ne peut pas vérifier que ce fichier n'est pas versionné : il l'ignore, et l'accord
ne vaut que pour la session en cours.

Pour ne plus voir la pop-up, ajoutez les noms des serveurs dans `~/.claude/settings.json`.
Ce fichier est partagé par tous les comptes, une seule fois suffit :

```json
{
  "enabledMcpjsonServers": ["nom-du-serveur"]
}
```

Le nom est la clé du serveur dans `mcpServers` du `.mcp.json`. L'accord vaut ensuite dans
tous les dossiers : un autre projet qui déclare un serveur du même nom sera lancé sans
question. `ccm` ne l'ajoute donc jamais tout seul : c'est à vous de décider quels
programmes Claude Code peut lancer.

## Usage dans `ccm list`

`ccm list` demande l'usage en direct à l'API d'Anthropic (`/api/oauth/usage`, celle
qu'utilise `/usage` dans Claude Code), avec le jeton de chaque compte lu dans le trousseau.
Le jeton est passé à `curl` par l'entrée standard, jamais en argument.

Les comptes sont interrogés en parallèle. Chaque relevé est gardé 60 s dans `~/.ccm/usage/`
(réglable avec `CCM_USAGE_TTL`) : relancer `ccm list` pendant ce délai ne fait aucun appel.
L'API limite le nombre d'appels : après une réponse 429, `ccm` attend le délai `retry-after`
avant de réinterroger le compte et affiche entre-temps le dernier relevé, avec son âge.

Le jeton dure environ 8 h et `ccm` ne le renouvelle pas (c'est Claude Code qui le fait au
lancement). Si le jeton a expiré ou si l'appel échoue, `ccm list` affiche le relevé le plus
récent entre le sien et celui que Claude Code a mis en cache, suivi de son âge entre
parenthèses, par exemple « (il y a 2 h · jeton expiré) ».

## Installation

macOS uniquement, avec Claude Code déjà installé.

```sh
curl -fsSL https://raw.githubusercontent.com/freezer71/ccm/main/install.sh | zsh
```

Prérequis, `PATH`, mise à jour et désinstallation : voir [INSTALL.md](INSTALL.md).

## Tests

```sh
zsh test/ccm_test.zsh
```

## Licence

[MIT](LICENSE). Projet indépendant, sans lien avec Anthropic.
