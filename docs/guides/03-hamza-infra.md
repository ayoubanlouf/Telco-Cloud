# Guide Rôle 3 — Cloud Infrastructure (Hamza)

**Dossier :** `infra/`  
**Exigences :** `EF-04`, `EF-12`, `ENF-01`, `ENF-02`, `ENF-07` | **Livrables :** `L2`, `L8`

## Versions figées
- VM : Ubuntu `24.04 LTS` via Multipass (`4` à `5` Go RAM, swap `2` Go)
- Kubernetes : `k3s` (canal `stable`)
- Automatisation : Ansible (paquet Ubuntu) + Helm `3`

## Compatibilité VirtualBox / Hyper-V
- Dans les scripts `infra/`, lors de l'analyse de `multipass info`, ignorer l'IP NAT `10.0.2.15` (VirtualBox) pour récupérer l'IP joignable depuis l'hôte Windows.

## Étapes pas à pas
1. **Phase 0 :** Installer Git, VS Code, Multipass, cloner le repo.
2. **Phase 1 :** Créer la VM commune (`-Light` sur PC 8 Go, ou standard sur 16 Go), exécuter Ansible (module noyau `sctp` + k3s + CNI choisi), donner accès à l'équipe, prendre le snapshot `base`.
3. **Phase 2 :** Relever `free -h` et prendre le snapshot `integration-1`.
4. **Phase 3 :** Maintenir les snapshots et faire un essai à blanc de `chaos.sh`.
5. **Phase 4 :** Exécuter les 4 scénarios de panne (AMF, UPF, dérive) avec Amine, noter les temps de rétablissement (`< 1 min` pour un pod supprimé), prendre le snapshot `avant-demo`.
6. **Phase 5 :** Tester la restauration du snapshot `avant-demo` la veille de la soutenance.
