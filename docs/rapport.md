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
Les plages d'adresses, la matrice des flux et les commandes sont dans [network/README.md](../network/README.md). Cette section donne les choix, les preuves et les limites.

**Le réseau des pods.** Sur N2, l'antenne et l'AMF se parlent en SCTP : le réseau des pods doit le transporter, et le pare-feu doit savoir le filtrer. **Calico** v3.33.1 fait les deux, et son interface Whisker montre les flux refusés. flannel transporte SCTP mais ne filtre rien lui-même : k3s lui ajoute un contrôleur de règles. Cilium ne prend SCTP en charge qu'en version bêta. Un essai a confirmé ce choix avant l'installation de la 5G : un message envoyé en SCTP à travers un Service revient à l'expéditeur, dans la VM puis sur l'EC2.

**Le pare-feu entre pods.** Sans règle, n'importe quel pod du cluster atteint la base des abonnés. Nous avons fermé cet accès en deux temps, pour ne pas couper la 5G d'un coup :
- **phase 1** : le namespace `open5gs` n'accepte que ses propres pods, Prometheus et le nœud ;
- **phase 2** : tout est refusé, puis chaque interface 5G est rouverte entre les seules fonctions qui l'utilisent.

`test-firewall.sh` tente sept connexions et les compare au résultat attendu pour la phase active.

| Connexion tentée | Phase 0 (EC2) | Phase 1 (EC2) | Phase 2 (VM) |
|---|---|---|---|
| Pod étranger → AMF | ouvert | **bloqué** | **bloqué** |
| Pod étranger → MongoDB | ouvert | **bloqué** | **bloqué** |
| Prometheus → métriques de l'AMF | ouvert | ouvert | ouvert |
| Faux téléphone → MongoDB | ouvert | ouvert | **bloqué** |
| Faux téléphone → AMF | ouvert | ouvert | **bloqué** |
| UPF → AMF (téléphone passé par le tunnel) | non essayé | non essayé | **bloqué** |
| UDR → MongoDB (légitime) | ouvert | ouvert | ouvert |
| Écarts avec l'attendu | 0 sur 6 | 0 sur 6 | 0 sur 7 |

La phase 1 laisse un trou connu : le téléphone compromis. La phase 2 le referme sur deux chemins :
- **en direct** : le faux téléphone du tableau n'atteint plus ni l'AMF ni la base ;
- **par le tunnel 5G** : un téléphone sort avec l'adresse de l'UPF, qui est un pod du cœur. Une règle de sortie limite donc l'UPF à Internet et à ce dont il a besoin.

Nous avons mesuré ce second chemin dans la VM, depuis un téléphone simulé :

| Depuis un téléphone, par le tunnel | Sans la règle de sortie | Avec la règle |
|---|---|---|
| AMF, SMF, NRF et UDR (7777) | ouvert | **bloqué** |
| Machine : SSH (22) et API Kubernetes (6443) | ouvert | **bloqué** |
| MongoDB (27017) | bloqué | bloqué |
| Internet, DNS du cluster et `iperf3` | ouvert | ouvert |

Après chaque phase, `test-ue.sh` confirme que la 5G fonctionne toujours.

**Le pare-feu de la machine.** `ufw` n'accepte que SSH, l'API de Kubernetes et les réseaux des pods et des Services. Dans la VM, les ports internes 5473 (Calico) et 10250 (kubelet) répondaient au PC ; `ufw` les ferme. Sur l'EC2, le groupe de sécurité AWS n'ouvre que SSH, et `ufw` ajoute une deuxième barrière. Depuis Internet, sur sept ports testés (22, 80, 443, 3000, 6443, 8080 et 10250), seul le 22 répond.

**Le chemin d'un paquet.** Quatre captures prises dans la VM le montrent :

| Capture | Ce qu'elle prouve |
|---|---|
| [reseau-n2-sctp.txt](captures/reseau-n2-sctp.txt) | N2 : l'AMF et l'antenne entretiennent leur association SCTP, à travers un Service |
| [reseau-n3-gtpu.txt](captures/reseau-n3-gtpu.txt) | N3 : les pings du téléphone voyagent dans un tunnel UDP 2152 entre l'antenne et l'UPF |
| [reseau-n6-nat.txt](captures/reseau-n6-nat.txt) | N6 : l'UPF remplace l'adresse des téléphones (`10.45.0.0/16`) par la sienne |
| [reseau-trajet.txt](captures/reseau-trajet.txt) | Le premier saut est `10.45.0.1`, l'UPF : le paquet traverse bien la 5G avant de sortir |

Sur l'EC2, un paquet change trois fois d'adresse avant Internet : l'UPF met celle de son pod, Calico celle de la machine, AWS l'adresse publique. Dans la VM, Windows puis la box remplacent AWS.

**La MTU.** Un paquet de téléphone fait au plus 1400 octets. Le tunnel N3 en ajoute 44 (IP 20, UDP 8, GTP-U 16), soit 1444 : il tient dans les 1450 octets des pods. Un ping de 1400 octets, fragmentation interdite, passe sans perte.

| Mesure | Commande | Résultat (EC2 ou VM) |
|---|---|---|
| SCTP entre pods, par un Service | `network/README.md`, 5.2 | VM et EC2 : `SCTP-OK` |
| Pare-feu phase 1, puis 5G toujours OK | `./network/tests/test-firewall.sh`, `./5g-ran/tests/test-ue.sh` | EC2 : 0 écart sur 6, 5G OK |
| Pare-feu phase 2, puis 5G toujours OK | les mêmes | VM : 0 écart sur 6, 5G OK ; EC2 : à faire après la fusion de la phase 2 |
| Sortie de l'UPF (septième connexion), puis 5G toujours OK | les mêmes | VM : 0 écart sur 7, 5G OK, aussi après un redémarrage de l'UPF ; EC2 : à faire après la fusion |
| `ufw` actif, port 22 ouvert | `sudo ufw status verbose` | VM et EC2 : `Status: active`, 22 ouvert |
| Ports visibles depuis Internet | connexions TCP depuis un PC extérieur | EC2 : le 22 seul, sur 7 testés |
| Chemin d'un paquet de téléphone | `network/README.md`, 19.3 (`traceroute`, `tcpdump` N2 et N3) | VM : premier saut `10.45.0.1` (l'UPF) ; N2 et N3 capturées |
| Plus gros paquet sans fragmentation | `ping -M do -s 1372 -I uesimtun0 8.8.8.8` dans un pod UE | VM : 1400 octets, 4 réponses sur 4 |

**Limites.**
- Un seul nœud : le SCTP entre deux machines n'a été essayé que dans le labo Docker, ci-dessous.
- N2, N3, N4 et N6 partagent l'unique interface de chaque pod. Un opérateur les séparerait (Multus, VLAN).
- Depuis l'UPF, le DNS et le port N4 du SMF (UDP 8805) restent joignables : l'UPF s'en sert, et le pare-feu ne distingue pas l'UPF d'un téléphone passé par le tunnel.
- MongoDB ne demande pas de mot de passe : seul le pare-feu protège les abonnés.
- `test-firewall.sh` ne tente que des connexions TCP. SCTP, GTP-U et PFCP passent, puisque la 5G fonctionne, mais leur blocage depuis un autre pod n'est pas testé.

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
