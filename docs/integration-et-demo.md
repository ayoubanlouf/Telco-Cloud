# Intégration, démo finale et questions du jury

Chacun prépare sa partie dans **sa VM**. Les intégrations et la démo se font sur le **cluster commun** : une instance AWS EC2 (Ubuntu 24.04, 8 Go), installée par le même playbook Ansible que les VM ([infra/README.md](../infra/README.md)).
La Personne 3 prend une **image de l'instance** (AMI) à chaque jalon : `base`, `integration-1`, `avant-demo`.

## 🚪 Porte n°1 (étape 9) : le choix du CNI
- [ ] **P2** : `SCTP-OK` s'affiche dans une VM installée avec Calico, la mini 5G ping Internet (étape 5)
- [ ] **P4** : le projet est dans `main`, la CI y est verte, `main` est protégée (étape 8)
- [ ] **P2 et P4** : la PR `k3s_cni: calico` est fusionnée ; si le test SCTP a échoué, l'équipe garde `flannel`

## 🔗 Porte n°2 (étapes 9bis à 11) : le MVP sur le cluster commun
- [ ] **P1** : EC2 créée, toute l'équipe s'y connecte avec `ssh telco`
- [ ] **P3** : `ansible-playbook site.yml` sans erreur, nœud `Ready`, module `sctp` chargé, image `base` prise
- [ ] **P2** : `SCTP-OK` sur l'EC2 ; matrice des flux relue avec P1
- [ ] **P1** : `check-core.sh` et `test-ue.sh` verts (**ping 8.8.8.8 à travers la 5G**)
- [ ] **P5** : Grafana s'ouvre sur `http://localhost:3000`, par le tunnel SSH
- [ ] **P3** : RAM relevée (`free -h`), image `integration-1` prise

**Si la 5G ne marche pas ici, on répare avant de continuer** : pas d'Argo CD avant la porte n°2.

## 🔗 Porte n°3 (étapes 12 à 17) : tout passe par Git
- [ ] Installations manuelles supprimées (`helm uninstall`), puis `./gitops/bootstrap/install-argocd.sh`
- [ ] Toutes les applications Argo CD sont `Synced` et `Healthy`
- [ ] `test-ue.sh` toujours vert
- [ ] Prometheus : cibles AMF/SMF/UPF/PCF et `ue-probe-exporter` `UP` ; dashboard « 5G Core - Telco Cloud » avec des données ; 8 alertes chargées
- [ ] **P2** : pare-feu phase 1 actif par Argo CD, `./network/tests/test-firewall.sh` sans écart, 5G toujours OK
- [ ] **P3** : image à jour, essai à blanc de `chaos.sh`, recréation de zéro chronométrée (moins de 30 min)
- [ ] Une modification de **chaque** membre est passée par PR + CI + Argo CD

## 🎭 Répétition générale (étape 22)
- [ ] Slice URLLC actif (UE en `10.46.x.x`)
- [ ] **P2** : pare-feu phase 2 actif, `test-firewall.sh` sans écart, démo « pod pirate et faux UE bloqués » prête
- [ ] Les 4 scénarios de `chaos.sh` répétés, temps de rétablissement notés, au moins 3 alertes vues
- [ ] Chiffres du test de charge relevés
- [ ] Démo complète jouée en **moins de 12 minutes**, deux fois
- [ ] **Vidéo de secours** enregistrée (OBS Studio), copiée sur deux PC
- [ ] Image `avant-demo` prise, restauration testée

**Ensuite, c'est le gel (étape 23)** : plus aucune nouvelle fonctionnalité, seulement des corrections, le rapport et les répétitions.

### Si l'équipe est en retard
Couper dans cet ordre : 1. le VPN ; 2. la phase 2 du pare-feu ; 3. les mesures `iperf3` ; 4. le slice URLLC.
Ne jamais couper : le MVP 5G, Argo CD, le dashboard Grafana, la démo de panne.

---

## 🎬 Scénario de la démo finale (environ 12 min)

**Préparation (30 min avant)** :
1. Démarrez l'EC2, mettez sa nouvelle IP dans `~/.ssh/config`, connectez-vous avec `ssh telco`.
2. Attendez que les applications soient `Synced` / `Healthy` : `kubectl -n argocd get applications`.
3. Lancez `./infra/scripts/chaos.sh recover-ran`, puis `./5g-ran/tests/test-ue.sh`.
4. Lancez `./infra/scripts/open-uis.sh`. Sur le PC de présentation, ouvrez Grafana (dashboard 5G, 15 dernières minutes), Argo CD, Whisker, et un terminal avec `kubectl -n open5gs get pods -w`.
5. Testez le réseau de la salle : s'il bloque SSH, passez sur le partage de connexion d'un téléphone.

Le slice URLLC est **désactivé** avant la démo : la PR « slice RAN » est ouverte, CI verte, approuvée, **pas encore fusionnée**. Le cœur est déjà configuré pour le slice 2.

Argo CD regarde Git toutes les 3 minutes environ. Pendant la démo, clique sur **Refresh** dans l'application `root` après chaque fusion : le changement part tout de suite.

| Temps | Qui | Action | Message clé pour le jury |
|---|---|---|---|
| 0 à 1 min | P4 | Schéma d'architecture | « Git est la seule source de vérité » |
| 1 à 2 min | P3 | `kubectl get nodes`, arbre des applications Argo CD (tout vert) | « Le cluster se recrée avec deux commandes : Ansible, puis Argo CD » |
| 2 à 4 min | P1 | `./5g-ran/tests/test-ue.sh`, puis `nr-cli ... -e ps-list` | « Un téléphone simulé navigue à travers NOTRE cœur 5G » |
| 4 à 5 min | P5 | Dashboard Grafana : UE, sessions, latence, débit | « On voit ce que vit l'utilisateur » |
| 5 à 7 min | P1 + P4 | **Fusion de la PR slice** → **Refresh** de `root` → Argo CD crée `slice-urllc` → `test-ue.sh ueransim-urllc` (UE en 10.46.x.x) → panneau « sessions par slice ». P4 ouvre aussitôt la PR de retour (bouton **Revert**), un autre membre l'approuve | « Un slice réseau ajouté par une Pull Request » |
| 7 à 8 min | P2 | `./network/tests/test-firewall.sh` + Whisker : pod pirate et faux UE bloqués, 5G intacte | « Zero trust : un téléphone compromis ne voit que son antenne » |
| 8 à 10 min | P3 + P5 | `chaos.sh kill-upf` → alerte `UeDataPlaneDown` → `recover-ran` ; puis `chaos.sh drift` → Argo CD corrige | « Self-healing + alertes automatiques » |
| 10 à 11 min | P1 + P5 | `load-test.sh 60` → courbes de débit et de CPU | « Comportement sous charge, mesuré » |
| 11 à 12 min | P4 | Fusion de la PR de retour, CI verte → **Refresh** de `root` → le slice disparaît ; conclusion | « Rollback par Git, traçabilité totale » |

**Plan B** : en cas de panne pendant la démo, passez sur la vidéo de secours sans vous excuser. Avant ou après, l'image `avant-demo` remet le cluster dans un état connu ([infra/README.md](../infra/README.md), « Restaurer une image »).

---

## ❓ Questions probables du jury
| Question | Éléments de réponse |
|---|---|
| Pourquoi k3s sur une VM, et pas un Kubernetes managé (EKS) ? | Le SCTP (interface N2) et les interfaces TUN demandent de charger des modules dans le noyau des nœuds, et on voulait tout maîtriser. k3s est léger (il tient dans une VM de 4 Go) et c'est du Kubernetes standard : le même code GitOps marcherait sur un cluster managé. Budget : les crédits gratuits d'AWS |
| Pourquoi une VM par personne, puis un cluster commun ? | Chacun avance et casse sans gêner les autres. Le même playbook Ansible installe la VM et l'EC2 : ce qui marche dans l'une marche dans l'autre |
| Pourquoi Calico comme CNI ? | SCTP pris en charge, règles de pare-feu par protocole et par port, visualisation des flux (Whisker), plus léger que Cilium sur des VM de 4 Go |
| Différence plan de contrôle / plan usager ? | AMF/SMF = contrôle (signalisation) ; UPF = données. Séparés (CUPS) : on peut placer l'UPF près des utilisateurs (edge). Montré par `kill-amf` |
| Qu'est-ce qu'un slice ? | Un réseau logique dédié (S-NSSAI = SST + SD) sur la même infrastructure ; ici un sous-réseau, un DNN et une interface UPF dédiés |
| Pourquoi pas d'auto-scaling automatique (HPA) ? | Les NF 5G ont un état (sessions, associations SCTP/PFCP) ; le scaling se fait par ajout d'instances/slices maîtrisé par GitOps |
| Pourquoi GitOps (pull) plutôt qu'une CI qui déploie (push) ? | Aucun identifiant du cluster dans GitHub ; aucun port du cluster ouvert à la CI ; détection et correction de la dérive (self-heal) ; historique et rollback par Git |
| Et la sécurité ? | Pare-feu Calico « zero trust » en 2 phases et testé automatiquement ; sur l'EC2, seul le port SSH est ouvert, les interfaces web passent par un tunnel ; `ufw` sur la machine ; RBAC minimal de l'exporter, conteneur non-root ; aucun secret dans Git (scan bloquant) ; Trivy épinglé après l'attaque supply-chain de mars 2026 |
| Quelles sont les limites ? | Radio simulée (UERANSIM), clés de test, un seul nœud, pas de haute disponibilité de MongoDB, pas de réseaux séparés par interface (Multus), le gNB simulé ne se reconnecte pas toujours seul |
| Comment passer en production ? | Plusieurs nœuds, UPF sur un nœud dédié (DPDK/SR-IOV), réseaux séparés N2/N3/N6 (Multus), MongoDB répliqué, secrets externes (Vault/Sealed Secrets), vraie RAN |
