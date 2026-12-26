#!/usr/bin/env bash
# Copie locale des manifestes de Calico : ajouter une nouvelle version - Personne 2 (Réseau & Sécurité)
# Usage, depuis la racine du repo (Git Bash, Linux, macOS, WSL) :
#   ./network/calico/upstream/update.sh v3.34.0
# Télécharge par api.github.com, qui passe aussi sur les réseaux bloquant raw.githubusercontent.com.
set -euo pipefail

VERSION="${1:-}"
if [[ ! "$VERSION" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Usage : $0 <version de Calico, ex. v3.34.0>"
  exit 1
fi
HERE="$(cd "$(dirname "$0")" && pwd)"
DEST="$HERE/$VERSION"
API="https://api.github.com/repos/projectcalico/calico/contents/manifests"
FILES=(v3_projectcalico_org-v1beta1.yaml v3_projectcalico_org.yaml tigera-operator.yaml)

mkdir -p "$DEST"
for f in "${FILES[@]}"; do
  echo "==> $f ($VERSION)"
  # --ssl-revoke-best-effort : sous Windows, n'échoue pas si le serveur de révocation est injoignable
  curl -fsSL --retry 2 --ssl-revoke-best-effort -H "Accept: application/vnd.github.raw" \
    -o "$DEST/$f" "$API/$f?ref=$VERSION"
done
# Format standard « empreinte  fichier » (Git Bash écrit « empreinte *fichier »)
(cd "$DEST" && sha256sum "${FILES[@]}" | sed 's/ \*/  /' > SHA256SUMS)

echo
echo "Calico $VERSION copié dans network/calico/upstream/$VERSION. Reste à faire :"
echo "  - remplacer l'ancienne version dans infra/k3d/lab.ps1 (-CalicoVersion), infra/k3d/lab.sh (CALICO_VERSION)"
echo "    et infra/plan-b-vm/ansible/group_vars/all.yml (calico_version), puis supprimer l'ancien dossier ;"
echo "  - recréer le labo Calico pour tester, puis ouvrir une Pull Request."
