#!/bin/zsh
# Tests de ccm : un faux `claude` et un faux `security` enregistrent ce qu'on leur passe.
emulate -L zsh
setopt no_unset

ROOT=${0:A:h:h}
CCM=$ROOT/bin/ccm
fails=0

setup() {
  T=$(mktemp -d)
  export HOME=$T/home CCM_HOME=$T/ccm CCM_SHARED=$T/home/.claude
  mkdir -p $HOME $CCM_SHARED/projects $T/bin
  print -r -- '{"oauthAccount":{"emailAddress":"main@example.com"},"mcpServers":{"m":{"command":"x"}}}' > $HOME/.claude.json
  cat > $T/bin/claude <<'EOF'
#!/bin/zsh
print -r -- "CONFIG=${CLAUDE_CONFIG_DIR-<unset>}" > $LOG
# Les réglages ajoutés par ccm sont notés à part, le reste tel quel.
if [[ ${1-} == --settings && ${2-} == "{"* ]]; then print -r -- "SETTINGS=$2" >> $LOG; shift 2; fi
print -r -- "ARGS=$*" >> $LOG
EOF
  cat > $T/bin/security <<'EOF'
#!/bin/zsh
print -r -- "security $*" >> $LOG.security
[[ $1 == find-generic-password && -n ${FAKE_CREDS-} ]] && print -r -- $FAKE_CREDS
exit 0
EOF
  cat > $T/bin/curl <<'EOF'
#!/bin/zsh
# Faux curl : -o reçoit le corps, -D les en-têtes, la sortie le code HTTP.
print -r -- "$*" >> $LOG.curl
cat >> $LOG.curl
local body= headers=
while (( $# )); do
  case $1 in -o) body=$2; shift ;; -D) headers=$2; shift ;; esac
  shift
done
[[ -n ${FAKE_CURL_FAIL-} ]] && { print -n 000; exit 7 }
[[ -n $headers ]] && print -r -- "retry-after: 300" > $headers
[[ -n $body ]] && print -r -- $FAKE_USAGE > $body
print -n ${FAKE_CODE:-200}
EOF
  chmod +x $T/bin/claude $T/bin/security $T/bin/curl
  export PATH=$T/bin:$PATH LOG=$T/log CCM_SECURITY=$T/bin/security
}

real() { print -r -- ${1:A} }

check() { # check <description> <commande...>
  local desc=$1; shift
  if "$@" >/dev/null 2>&1; then print -r -- "ok   $desc"
  else print -r -- "FAIL $desc"; fails=$((fails + 1)); fi
}

setup

check "add crée un profil"                $CCM add pro
check "~/.ccm n'est lisible que par soi"  test "$(stat -f %Lp $CCM_HOME)" = 700
dir=$(real $CCM_HOME/profiles/pro)
check "projects est partagé"              test "$(real $dir/projects)" = "$(real $CCM_SHARED/projects)"
check "history.jsonl est partagé"         test "$(readlink $dir/history.jsonl)" = "$CCM_SHARED/history.jsonl"
check "settings.json est partagé"         test -L $dir/settings.json
check "plans est propre au compte"        eval "test -d $dir/plans && test ! -L $dir/plans"
rm -r $dir/plans && ln -s $CCM_SHARED/plans $dir/plans && $CCM pro
check "ancien lien plans remplacé"        eval "test -d $dir/plans && test ! -L $dir/plans"
check "les serveurs MCP sont copiés"      grep -q '"m"' $dir/.claude.json
check "le profil est un JSON valide"      plutil -convert xml1 -o /dev/null $dir/.claude.json

$CCM pro -c --model opus
check "lance claude avec le bon dossier"  grep -qx "CONFIG=$dir" $LOG
check "transmet les arguments"            grep -qx "ARGS=-c --model opus" $LOG

CLAUDE_CONFIG_DIR=/autre $CCM main
check "main n'utilise pas CLAUDE_CONFIG_DIR" grep -qx "CONFIG=<unset>" $LOG
check "main n'ajoute aucun réglage"       eval "! grep -q '^SETTINGS=' $LOG"

# Claude Code refuse d'écrire à travers un lien : ccm lui donne les vrais
# chemins des plans et de la mémoire, sous ~/.claude.
shared=${CCM_SHARED:A}
settings() { sed -n 's/^SETTINGS=//p' $LOG }
memory_of() { print -r -- "\"autoMemoryDirectory\":\"$shared/projects/$1/memory\"" }
mkdir -p "$T/hors-git/a.b_c d"
w=$(cd "$T/hors-git/a.b_c d" && pwd -P)
(cd "$T/hors-git/a.b_c d" && $CCM pro)
check "mémoire hors Git : dossier courant" eval "settings | grep -qF '$(memory_of ${w//[^A-Za-z0-9]/-})'"
check "réglages = JSON valide"            eval "settings | plutil -convert xml1 -o /dev/null -"
check "arguments inchangés avec réglages" grep -qx "ARGS=" $LOG
g0() { git -c user.name=t -c user.email=t@example.com "$@" }
mkdir -p $T/depot && g0 -C $T/depot init -q && g0 -C $T/depot commit -q --allow-empty -m x
mkdir -p $T/depot/sous/dossier && g0 -C $T/depot worktree add -q $T/arbre 2>/dev/null && mkdir -p $T/arbre/sous
r=$(cd $T/depot && pwd -P)
(cd $T/depot/sous/dossier && $CCM pro)
check "mémoire dans Git : racine du dépôt" eval "settings | grep -qF '$(memory_of ${r//[^A-Za-z0-9]/-})'"
(cd $T/arbre/sous && $CCM pro)
check "mémoire d'un worktree : dépôt principal" eval "settings | grep -qF '$(memory_of ${r//[^A-Za-z0-9]/-})'"
mkdir -p "$T/hors-git/été"
(cd "$T/hors-git/été" && $CCM pro)
check "accent : mémoire laissée à Claude Code" eval "! settings | grep -q autoMemoryDirectory"
check "accent : aucun réglage ajouté"     eval "! grep -q '^SETTINGS=' $LOG"
long=$T/hors-git/${(l:210::x:)${:-}}
mkdir -p $long
(cd $long && $CCM pro)
check "chemin long : mémoire laissée à Claude Code" eval "! settings | grep -q autoMemoryDirectory"
$CCM pro --settings /mes/reglages.json
check "--settings de l'utilisateur respecté" eval "! grep -q '^SETTINGS=' $LOG && grep -qx 'ARGS=--settings /mes/reglages.json' $LOG"

# Quelques lettres suffisent : le compte le plus précis est choisi.
$CCM add kouma >/dev/null && $CCM add kouma-labs >/dev/null && $CCM add perso >/dev/null
kdir=$(real $CCM_HOME/profiles/kouma) kldir=$(real $CCM_HOME/profiles/kouma-labs)
$CCM kouma 2>$T/err
check "nom exact = ce compte"             grep -qx "CONFIG=$kdir" $LOG
check "nom exact = rien n'est signalé"    test ! -s $T/err
$CCM k 2>$T/err
check "début du nom = le plus court"      grep -qx "CONFIG=$kdir" $LOG
check "le compte choisi est signalé"      grep -q "kouma" $T/err
$CCM labs
check "morceau du nom"                    grep -qx "CONFIG=$kldir" $LOG
$CCM kouma
$CCM kl
check "lettres dans l'ordre"              grep -qx "CONFIG=$kldir" $LOG
$CCM P -c
check "sans tenir compte de la casse"     grep -qx "CONFIG=$(real $CCM_HOME/profiles/pro)" $LOG
$CCM add lapin-de-test >/dev/null
check "début du nom avant morceau"        eval "$CCM la 2>&1 >/dev/null | grep -q '« lapin-de-test »'"
$CCM rm lapin-de-test >/dev/null

# Sans nom : le dernier compte lancé.
$CCM kl >/dev/null 2>&1
$CCM
check "sans argument = dernier compte"    grep -qx "CONFIG=$kldir" $LOG
$CCM -c --model opus
check "options seules = dernier compte"   grep -qx "CONFIG=$kldir" $LOG
check "options seules = transmises"       grep -qx "ARGS=-c --model opus" $LOG
$CCM rename kouma-labs labs
$CCM
check "le dernier compte suit un renommage" grep -qx "CONFIG=$kldir" $LOG
$CCM rm labs >/dev/null
$CCM
check "dernier compte supprimé = main"    grep -qx "CONFIG=<unset>" $LOG
check "help affiche l'aide"               eval "$CCM help | grep -q 'ccm add'"
$CCM rm kouma >/dev/null && $CCM rm perso >/dev/null

check "rename garde le même dossier"      $CCM rename pro travail
check "le nouveau nom pointe au même endroit" test "$(real $CCM_HOME/profiles/travail)" = "$dir"
check "l'ancien nom n'existe plus"        test ! -e $CCM_HOME/profiles/pro

print -r -- '{"oauthAccount":{"emailAddress":"pro@example.com"}}' > $dir/.claude.json
check "list affiche les emails"           eval "$CCM list | grep travail | grep -q pro@example.com"
check "list affiche main"                 eval "$CCM list | grep main | grep -q main@example.com"

now_ms=$(( $(date +%s) * 1000 ))
cat > $dir/.claude.json <<EOF
{"oauthAccount":{"emailAddress":"pro@example.com"},
 "cachedUsageUtilization":{"fetchedAtMs":$((now_ms - 7200000)),"utilization":{
   "five_hour":{"utilization":34,"resets_at":"2000-01-01T00:00:00.1+00:00"},
   "seven_day":{"utilization":70,"resets_at":"2999-01-01T00:00:00.1+00:00"}}}}
EOF
check "list affiche l'usage de la semaine" eval "$CCM list | grep travail | grep -q '70%'"
check "session expirée = réinitialisée"   eval "$CCM list | grep travail | grep -q 'réinit'"
check "list affiche l'âge du relevé"       eval "$CCM list | grep travail | grep -q 'il y a 2 h'"
check "pas d'usage = tiret"               eval "$CCM list | grep main | grep -q ' — '"
# Colonne SESSION au même caractère en en-tête et sous « (pas connecté) ».
col() { local LC_ALL=en_US.UTF-8 l=$1; l=${l%%$2*}; print ${#l} }
aligned() {
  local LC_ALL=en_US.UTF-8 out=("${(@f)$(env -u LANG -u LC_ALL $CCM list)}") nc
  nc=${(M)out:#*pas connecté*}
  [[ -n $nc ]] && (( $(col $out[1] SESSION) == $(col $nc —) ))
}
print -r -- '{}' > $T/vide.json && cp $dir/.claude.json $T/pro.json && cp $T/vide.json $dir/.claude.json
check "colonnes alignées malgré les accents" aligned
cp $T/pro.json $dir/.claude.json

# Usage en direct : jeton lu dans le trousseau, envoyé à l'API d'usage.
calls() { grep -c "^-sS" $LOG.curl 2>/dev/null || print 0 }
export FAKE_CREDS="{\"claudeAiOauth\":{\"accessToken\":\"sk-ant-oat-SECRET\",\"expiresAt\":$((now_ms + 3600000))}}"
export FAKE_USAGE='{"five_hour":{"utilization":12.0,"resets_at":"2999-01-01T00:00:00.1+00:00"},"seven_day":{"utilization":45.0,"resets_at":"2999-01-01T00:00:00.1+00:00"}}'
check "list affiche l'usage en direct"    eval "$CCM list | grep travail | grep '12%' | grep '45%' | grep -qv '('"
check "le jeton n'est pas dans les arguments" eval "! grep -v '^Authorization' $LOG.curl | grep -q SECRET"
check "le jeton est envoyé en en-tête"    grep -q '^Authorization: Bearer sk-ant-oat-SECRET' $LOG.curl
check "main lit sa propre entrée"         grep -q 'find-generic-password -s Claude Code-credentials -w' $LOG.security
before=$(calls); $CCM list >/dev/null
check "pas de nouvel appel avant 60 s"    test $(calls) -eq $before

# L'API limite (429) : on garde le dernier relevé et on attend retry-after.
touch -t $(date -v-1H +%Y%m%d%H%M) $CCM_HOME/usage/*.json  # plus récent que le cache de Claude Code (2 h)
before=$(calls)
check "429 = dernier relevé conservé"     eval "FAKE_CODE=429 $CCM list | grep travail | grep -q '12%'"
check "429 = un appel par compte"         test $(calls) -eq $(( before + 2 ))
before=$(calls); $CCM list >/dev/null
check "429 = plus d'appel avant retry-after" test $(calls) -eq $before

rm -rf $CCM_HOME/usage
check "échec réseau = cache de Claude Code" eval "FAKE_CURL_FAIL=1 $CCM list | grep travail | grep -q '70%'"
rm -rf $CCM_HOME/usage
export FAKE_CREDS="{\"claudeAiOauth\":{\"accessToken\":\"sk-ant-oat-SECRET\",\"expiresAt\":$((now_ms - 1000))}}"
check "jeton expiré = cache, signalé"     eval "$CCM list | grep travail | grep '70%' | grep -q 'expiré'"
unset FAKE_CREDS FAKE_USAGE

check "refuse un nom réservé"            eval "! $CCM add list"
check "refuse un nom invalide"            eval "! $CCM add 'a b'"
check "refuse un doublon"                 eval "! $CCM add travail"
check "refuse un profil inconnu"          eval "! $CCM inconnu"

# Un nom n'est jamais un chemin, et rm ne supprime qu'un dossier de compte.
mkdir -p $HOME/Victime && touch $HOME/Victime/important
check "rm refuse un chemin"               eval "! $CCM rm ../../home/Victime"
check "rm ne supprime rien hors des comptes" test -f $HOME/Victime/important
check "lancer refuse un chemin"           eval "! $CCM ../../home/Victime"
ln -s $HOME/Victime $CCM_HOME/profiles/piege
check "rm refuse un lien hors des comptes" eval "! $CCM rm piege"
check "le dossier visé est intact"        test -f $HOME/Victime/important
rm $CCM_HOME/profiles/piege

# Une valeur lue dans un fichier n'est jamais exécutée par un calcul zsh.
rm -rf $CCM_HOME/usage && mkdir -p $CCM_HOME/usage
print -r -- 'path[$(touch '$T'/PWNED1)]' > $CCM_HOME/usage/Claude_Code-credentials.retry
cp $dir/.claude.json $T/claude.json.bak
print -r -- '{"cachedUsageUtilization":{"fetchedAtMs":"path[$(touch '$T'/PWNED2)]"}}' > $dir/.claude.json
export FAKE_CREDS='{"claudeAiOauth":{"accessToken":"x","expiresAt":"path[$(touch '$T'/PWNED3)]"}}'
$CCM list >/dev/null 2>&1
unset FAKE_CREDS
check "retry : pas d'exécution"           test ! -e $T/PWNED1
check "fetchedAtMs : pas d'exécution"     test ! -e $T/PWNED2
check "expiresAt : pas d'exécution"       test ! -e $T/PWNED3
mv $T/claude.json.bak $dir/.claude.json

check "rm supprime le profil"             $CCM rm travail
check "le dossier du compte est supprimé" test ! -e $dir
check "rm efface la connexion du trousseau" grep -q "delete-generic-password" $LOG.security
check "rm efface le cache d'usage"        eval "! ls $CCM_HOME/usage | grep -qv '^Claude_Code-credentials\.'"
check "les conversations restent"         test -d $CCM_SHARED/projects

check "rm main ne touche pas ~/.claude"   $CCM rm main
check "~/.claude est intact"              test -d $CCM_SHARED/projects

# update : git pull du clone d'où vient la commande, même appelée par un lien.
g() { git -c user.name=t -c user.email=t@example.com "$@" }
mkdir -p $T/up && g -C $T/up init -q && mkdir $T/up/bin && cp $CCM $T/up/bin/ccm &&
  g -C $T/up add . && g -C $T/up commit -qm "Version 1"
g clone -q $T/up $T/inst && ln -s $T/inst/bin/ccm $T/bin/ccm-lien
check "update : déjà à jour"              eval "$T/bin/ccm-lien update | grep -q 'déjà à jour'"
print '# nouveauté' >> $T/up/bin/ccm && g -C $T/up commit -qam "Ajouter une nouveauté"
check "update : récupère les nouveautés"  eval "$T/bin/ccm-lien update | grep -q 'Ajouter une nouveauté'"
check "update : le script est à jour"     grep -q '# nouveauté' $T/inst/bin/ccm
check "update : refuse des arguments"     eval "! $T/bin/ccm-lien update x"
mkdir -p $T/nogit/bin && cp $CCM $T/nogit/bin/ccm
check "update : hors d'un clone = erreur" eval "! GIT_CEILING_DIRECTORIES=$T $T/nogit/bin/ccm update"

rm -rf $T
(( fails == 0 )) && print "Tous les tests passent." || { print "$fails échec(s)."; exit 1; }
