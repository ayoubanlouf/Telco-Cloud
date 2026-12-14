# Checklist Intégration & Démonstration

Document de référence pour la **Porte n°3 (Intégration n°2)** et la **répétition générale (< 12 min)**.

## 1. Intégration n°2 (Porte n°3)
- [ ] Toutes les applications Argo CD (`5g-core`, `5g-ran`, `monitoring`, `network`) sont `Synced` et `Healthy`
- [ ] `./5g-core/tests/check-core.sh` est vert (toutes NF prêtes, abonnés en base)
- [ ] `./5g-ran/tests/test-ue.sh` est vert (gNB connectée, UE enregistrés en `10.45.x.x`, ping `8.8.8.8`)
- [ ] Cibles Prometheus `UP`, dashboard Grafana 5G alimenté, 8 alertes configurées
- [ ] Pare-feu Calico Phase 1 activé par PR sans couper la 5G
- [ ] Snapshots de sauvegarde créés et essai à blanc de `chaos.sh` validé
- [ ] Chaque membre de l'équipe a mergé au moins une Pull Request validée par la CI

## 2. Recette finale (10 critères d'acceptation)
1. `./5g-ran/tests/test-ue.sh` vert
2. `./5g-core/tests/check-core.sh` vert
3. Cluster recréé de zéro par scripts (`< 30 min`, sans intervention manuelle)
4. Toutes les apps Argo CD `Synced` et `Healthy` ; dérive manuelle annulée automatiquement
5. CI verte sur `main` et bloque une PR en erreur
6. Dashboard Grafana temps réel ; ≥ 3 alertes déclenchées lors des pannes
7. `./network/tests/test-firewall.sh` clean en phase 2, 5G fonctionnelle
8. UE du slice URLLC avec IP en `10.46.x.x`
9. Temps de rétablissement après panne (AMF, UPF, dérive) mesurés et notés
10. Démonstration complète `< 12 min`, répétée 2 fois (+ vidéo de secours)
