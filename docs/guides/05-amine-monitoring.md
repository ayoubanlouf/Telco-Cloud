# Guide Rôle 5 — Observability & Reliability (Amine)

**Dossier :** `monitoring/`  
**Exigences :** `EF-08`, `EF-09`, `EF-13`, `ENF-04`, `ENF-05` | **Livrables :** `L5`

## Versions figées
- Supervision : `kube-prometheus-stack 93.4.1` (collecte `15s`, rétention `2 jours`)

## Étapes pas à pas
1. **Phase 0 :** Installer Git, VS Code, Multipass, cloner le repo.
2. **Phase 1 (VM 4 Go) :** Installer `kube-prometheus-stack` avec Helm et vérifier l'accès Grafana.
3. **Phase 2 :** Déployer le monitoring sur le cluster commun.
4. **Phase 3 :** Passer au déploiement GitOps via Argo CD, vérifier toutes les cibles Prometheus `UP`, image exporter publique, tableau de bord 5G temps réel (gNB, UE, sessions, latence, débit, santé NF) et **8 alertes** Alertmanager.
5. **Phase 4 :** Mesurer débit & latence (`iperf3`, latence moyenne `< 100 ms`) avec Soufiane, et vérifier qu'au moins **3 alertes** se déclenchent lors des 4 scénarios de panne avec Hamza.
