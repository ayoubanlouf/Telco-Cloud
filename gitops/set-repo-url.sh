#!/usr/bin/env bash
# Remplace les valeurs « CHANGE-ME » par l'adresse de VOTRE repo GitHub - Personne 4 (une seule fois)
# Usage (Git Bash sous Windows, ou Linux) :
#   ./gitops/set-repo-url.sh https://github.com/mon-equipe/telco-cloud-5g.git
set -euo pipefail

URL="${1:-}"
if [[ ! "$URL" =~ ^https://github\.com/[^/]+/[^/]+\.git$ ]]; then
  echo "Usage : $0 https://github.com/<organisation>/<repo>.git"
  exit 1
fi

# Propriétaire du repo, en minuscules (obligatoire pour les images ghcr.io)
OWNER="$(echo "$URL" | sed -E 's#^https://github\.com/([^/]+)/.*#\1#' | tr '[:upper:]' '[:lower:]')"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

grep -rl --include='*.yaml' 'https://github.com/CHANGE-ME/telco-cloud-5g.git' "$ROOT/gitops" \
  | xargs -r sed -i "s#https://github.com/CHANGE-ME/telco-cloud-5g.git#${URL}#g"
grep -rl --include='*.yaml' 'ghcr.io/change-me/' "$ROOT/monitoring" \
  | xargs -r sed -i "s#ghcr.io/change-me/#ghcr.io/${OWNER}/#g"

echo "✅ Repo Git     : $URL"
echo "✅ Image GHCR   : ghcr.io/${OWNER}/ue-probe-exporter"
echo
echo "Vérification (il ne doit rester aucun CHANGE-ME) :"
grep -rni 'change-me' "$ROOT/gitops" "$ROOT/monitoring" --include='*.yaml' || echo "   aucun ✅"
