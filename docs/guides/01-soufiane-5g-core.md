# Guide Rôle 1 — 5G Core & Telecom (Soufiane)

**Dossiers :** `5g-core/`, `5g-ran/`  
**Exigences :** `EF-01`, `EF-02`, `EF-03`, `EF-11`, `EF-13` | **Livrables :** `L3`, `L7`

## Versions figées
- Open5GS : `2.8.0` (chart Gradiant `2.4.1`) — secours MongoDB `4.4` si CPU sans AVX
- UERANSIM : `3.2.6` (chart Gradiant `0.2.6`)
- Slices : `eMBB` (SST 1, `10.45.0.0/16`) et `URLLC` (SST 2, `10.46.0.0/16`)

## Étapes pas à pas
1. **Phase 0 :** Installer Git, VS Code, Multipass (VirtualBox ou Hyper-V), cloner le repo.
2. **Phase 1 (VM 4 Go) :** Déployer Open5GS + UERANSIM via Helm, créer automatiquement les abonnés de test (visibles dans WebUI), valider `./5g-core/tests/check-core.sh` et `./5g-ran/tests/test-ue.sh` (ping `8.8.8.8` via `uesimtun0`, IP `10.45.x.x`).
3. **Phase 2 (MVP) :** Déployer cœur + RAN sur le cluster commun et valider la Porte n°2.
4. **Phase 3 (GitOps) :** Désinstaller les releases Helm manuelles pour laisser Argo CD gérer `5g-core/` et `5g-ran/` ; documenter les flux d'enregistrement et ajouter des UE par PR.
5. **Phase 4 (URLLC & Charge) :** Ouvrir la PR cœur puis la PR RAN pour le slice URLLC (`10.46.0.0/16`), puis mener le test de charge `iperf3` avec Amine.
