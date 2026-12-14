# Guide Rôle 4 — DevOps & GitOps (Ayoub)

**Dossiers :** `gitops/`, `.github/`  
**Exigences :** `EF-06`, `EF-07`, `ENF-03`, `ENF-06`, `ENF-08` | **Livrables :** `L1`, `L4`

## Versions figées
- GitOps : `Argo CD v3.6.2`
- CI : GitHub Actions + `Trivy 0.69.3` (scan bloquant)

## Étapes pas à pas
1. **Phase 0 :** Initialiser le repo, `set-repo-url.sh`, vérifier la CI dans Actions, inviter l'équipe.
2. **Phase 1 :** CI verte, activer la protection de la branche `main`, configurer `CODEOWNERS`, merger la PR CNI à la Porte n°1.
3. **Phase 3 :** Basculer le cluster sous Argo CD (`install-argocd.sh`), vérifier que toutes les apps sont `Synced` et `Healthy` (correction auto de dérive), animer la formation PR (30 min) jusqu'à ce que chacun ait mergé ≥ 1 PR.
4. **Phase 4 :** Préparer les 3 démos GitOps : rollback par `git revert`, correction auto de dérive manuelle, et CI qui bloque une PR en erreur.
