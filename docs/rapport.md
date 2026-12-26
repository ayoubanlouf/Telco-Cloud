# Rapport final : Telco Cloud 5G (modèle à remplir)

Livrable L9 du cahier des charges (étape 24) : l'architecture, une section par rôle et les résultats mesurés.
Chaque personne remplit **sa** section ; une personne désignée assemble le tout.
Ne mettez dans les tableaux que des **valeurs mesurées**, en précisant où : cluster commun (EC2) ou VM personnelle. Chaque ligne indique la commande qui produit le chiffre.

## 1. Introduction
- Contexte : le Telco Cloud (fonctions réseau en conteneurs, gérées comme des applications cloud).
- Problématique : déployer, faire évoluer, surveiller et sécuriser un cœur 5G de façon reproductible, avec des outils libres, des PC de 8 Go et un budget nul.
- Solution : Open5GS + UERANSIM sur k3s, dans une VM Ubuntu par personne puis sur un cluster commun AWS EC2, installés par le même playbook Ansible ; Git seule source de vérité (GitHub Actions + Argo CD) ; Prometheus et Grafana ; pare-feu Calico.

## 2. Architecture
- Schéma d'ensemble : `README.md`, section « Architecture » (à exporter en image).
- Versions utilisées : `README.md`, tableau « Versions utilisées ».
- Plan réseau et interfaces 5G (N2, N3, N4, N6, SBI) : `network/README.md`, « Le plan réseau ».
- Choix techniques et leurs raisons (k3s sur une VM plutôt qu'un Kubernetes managé, Calico plutôt que Cilium, GitOps « pull ») : `docs/integration-et-demo.md`, questions du jury.

## 3. Sections par rôle

### 3.1 Cœur 5G et RAN (Personne 1)
À inclure : les fonctions réseau et leur rôle, le flux d'enregistrement d'un UE (logs AMF et SMF), les abonnés, le slice URLLC, le test de charge.

| Mesure | Commande | Résultat (EC2 ou VM) |
|---|---|---|
| 5G de bout en bout | `./5g-ran/tests/test-ue.sh` | |
| Santé du cœur | `./5g-core/tests/check-core.sh` | |
| UE du slice URLLC en `10.46.x.x` | `./5g-ran/tests/test-ue.sh ueransim-urllc` | |
| Débit et latence sous charge (objectif : moins de 100 ms) | `./5g-ran/tests/load-test.sh 120`, puis Grafana | |

### 3.2 Réseau et sécurité (Personne 2)
À inclure (`network/README.md`, « Ta section du rapport ») : le plan réseau et la matrice des flux, le test SCTP et le choix du CNI, les deux phases du pare-feu, `ufw`, les captures, la chaîne des NAT, la MTU, les limites.

| Mesure | Commande | Résultat (EC2 ou VM) |
|---|---|---|
| SCTP entre pods, par un Service | `network/README.md`, 5.2 | |
| Pare-feu phase 1, puis 5G toujours OK | `./network/tests/test-firewall.sh`, `./5g-ran/tests/test-ue.sh` | |
| Pare-feu phase 2, puis 5G toujours OK | les mêmes | |
| `ufw` actif, port 22 ouvert | `sudo ufw status verbose` | |
| Chemin d'un paquet de téléphone | `network/README.md`, 19.3 (`traceroute`, `tcpdump` N2 et N3) | |

Mesures déjà faites par la Personne 2 dans le labo Docker, le plan de secours (PC de 8 Go, k3d, Calico v3.33.1, 2 nœuds) :

| Mesure | Résultat |
|---|---|
| Création du labo Calico, sur un Wi-Fi filtré | 334 s |
| État de Calico (`kubectl get tigerastatus`) | calico, goldmane, ippools, tiers, whisker : `True` |
| SCTP entre deux pods du même nœud, par le Service | `SCTP-OK` |
| SCTP entre les deux nœuds (tunnel VXLAN), par le Service et vers l'IP du pod | `SCTP-OK` |
| Traduction du Service SCTP par kube-proxy | règle iptables `-p sctp ... -j DNAT --to-destination <IP du pod>:38412` |
| Premier téléchargement de l'image de test `netshoot` (166 Mo) | 2 min à 2 min 30 s par nœud |
| RAM du labo Calico (`docker stats --no-stream`) | serveur 1,7 à 2,0 Gio, agent 0,73 Gio |

### 3.3 Infrastructure (Personne 3)
À inclure : les VM Multipass et l'EC2, le playbook Ansible commun, les images (AMI) et leur restauration, la recréation de zéro, les scénarios de panne.

Les temps de rétablissement sont ceux que `chaos.sh` affiche sur sa ligne `⏱️`.

| Mesure | Commande | Résultat (EC2 ou VM) |
|---|---|---|
| Recréation complète (objectif : moins de 30 min) | `infra/README.md`, étape 17 | |
| RAM utilisée avec tout le projet | `free -h` | |
| Panne de l'AMF : nouveau pod AMF prêt (objectif : moins d'1 min) | `./infra/scripts/chaos.sh kill-amf` | |
| Panne de l'UPF : nouveau pod UPF prêt (objectif : moins d'1 min) | `./infra/scripts/chaos.sh kill-upf` | |
| Retour du ping des UE après la panne de l'UPF | `./infra/scripts/chaos.sh recover-ran` | |
| Dérive corrigée par Argo CD | `./infra/scripts/chaos.sh drift` | |

### 3.4 CI/CD et GitOps (Personne 4)
À inclure : le schéma du pipeline, la protection de `main`, les applications Argo CD, la sécurité de la chaîne (Trivy).

| Mesure | Comment | Résultat |
|---|---|---|
| Temps « merge → pods à jour » | `gitops/README.md`, étape 21 | |
| Une Pull Request en erreur est bloquée | lien vers la PR | |
| Une modification manuelle est annulée | `./infra/scripts/chaos.sh drift` | |

### 3.5 Observabilité (Personne 5)
À inclure : l'architecture Prometheus, Grafana et Alertmanager, l'exporter des UE, le dashboard, les 8 alertes, des captures.

| Mesure | Comment | Résultat |
|---|---|---|
| Cibles Prometheus `UP` | Prometheus, page « Target health » | |
| Alertes déclenchées pendant les pannes (objectif : 3 ou plus) | Alertmanager pendant `chaos.sh` | |
| Latence et débit des UE au repos et sous charge | dashboard « 5G Core - Telco Cloud » | |

## 4. Recette : les 10 critères d'acceptation

| Critère | Résultat sur le cluster commun |
|---|---|
| 1. `./5g-ran/tests/test-ue.sh` est vert | |
| 2. `./5g-core/tests/check-core.sh` est vert | |
| 3. Le cluster se recrée de zéro avec les scripts en moins de 30 minutes, sans intervention manuelle | |
| 4. Toutes les applications Argo CD sont `Synced` et `Healthy` ; une modification manuelle est annulée | |
| 5. La CI est verte sur `main` et bloque une Pull Request en erreur ; aucun secret ni kubeconfig dans Git | |
| 6. Le dashboard affiche des données réelles ; au moins 3 alertes se déclenchent pendant les pannes | |
| 7. `./network/tests/test-firewall.sh` sans écart en phase 2, et la 5G fonctionne toujours | |
| 8. Des UE du slice URLLC obtiennent une IP en `10.46.x.x` | |
| 9. Les temps de rétablissement après panne sont mesurés (moins d'1 minute pour un pod supprimé) | |
| 10. La démonstration tient en moins de 12 minutes, a été répétée 2 fois, et sa vidéo de secours est prête | |

## 5. Limites et perspectives
- Limites : radio simulée, clés de test, un seul nœud, pas de haute disponibilité de MongoDB, pas de réseaux séparés par interface (Multus).
- Vers la production : plusieurs nœuds, UPF sur un nœud dédié (DPDK, SR-IOV), réseaux N2/N3/N6 séparés, MongoDB répliqué, secrets externes (Vault, Sealed Secrets), vraie RAN.

## 6. Annexes
- Les guides de chaque rôle (`5g-core/`, `5g-ran/`, `network/`, `infra/`, `gitops/`, `monitoring/`).
- Les captures d'écran et de paquets, nommées `<rôle>-<sujet>.png` ou `.txt`.
