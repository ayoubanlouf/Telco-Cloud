#!/usr/bin/env bash
set -euo pipefail

REPO_URL="${1:-https://github.com/ayoubanlouf/Telco-Cloud}"

echo "Setting repository URL to: ${REPO_URL}"

if [ -d "gitops" ]; then
  find gitops -type f \( -name "*.yaml" -o -name "*.yml" -o -name "*.sh" \) -print0 | while IFS= read -r -d '' file; do
    if grep -q "YOUR_REPO_URL" "$file"; then
      sed -i.bak "s|YOUR_REPO_URL|${REPO_URL}|g" "$file" && rm -f "${file}.bak"
      echo "Updated $file"
    fi
  done
fi

echo "Done."
