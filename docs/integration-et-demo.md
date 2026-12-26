# Intégration, démo finale et questions du jury

Les intégrations et la démo se font sur le **PC de démonstration** (celui de l'équipe qui a le plus de RAM), avec le labo k3d de la Personne 3 (`infra/README.md`).
Avec Docker, il n'y a pas de snapshot comme avec une VM : la parade est la **recréation** du labo (k3d puis Argo CD, moins de 30 minutes, `infra/README.md` étape 6).

## 🚪 Porte n°1 : jeudi 3 décembre, « le SCTP passe dans Docker »
- [ ] **Tous** : Docker Desktop, k3d, kubectl, Helm et Git installés ; `.\infra\k3d\lab.ps1 start` donne des nœuds `Ready`
- [ ] **P2** : test SCTP entre deux conteneurs réussi (`network/README.md`, phase 0)
- [ ] Si le test SCTP échoue : décision le jour même de passer au **plan B**, une VM (`infra/plan-b-vm/README.md`)
- [ ] **P4** : repo GitHub créé et poussé, toute l'équipe a cloné
- [ ] **P3** : PC de démonstration choisi

## 🔗 Porte n°2 : dimanche 6 décembre, « le MVP sur le PC de démonstration »
Tout le monde ensemble (1 à 2 h) :
- [ ] **P3** : labo recréé avec Calico (`lab.ps1 delete`, puis `lab.ps1 start -Cni calico`) ; `docker stats --no-stream` relevé. Si le réseau bloque `ghcr.io` : `lab.ps1 images` fait avant, une fois, sur un autre réseau (`infra/README.md`, étape 1)
- [ ] **P2** : Calico validé (`kubectl get tigerastatus`, SCTP entre pods) ; matrice des flux relue avec P1
- [ ] **P1** : `helm install open5gs ...` (sans `values-metrics.yaml`) puis `helm install ueransim-gnb ...` ; `check-core.sh` et `test-ue.sh` tout verts (**ping 8.8.8.8 à travers la 5G**)
- [ ] **P5** : `helm install monitoring ...`, Grafana ouvert sur `http://localhost:3000`
- [ ] **P4** : CI verte sur `main`, Argo CD testé dans un labo

## 🔗 Porte n°3 : mercredi 9 décembre, « tout passe par Git »
- [ ] Installations manuelles supprimées (`helm uninstall`), puis `./gitops/bootstrap/install-argocd.sh`
- [ ] Toutes les applications Argo CD `Synced` / `Healthy`
- [ ] `test-ue.sh` toujours vert
- [ ] Prometheus : cibles AMF/SMF/UPF/PCF + `ue-probe-exporter` `UP` ; dashboard « 5G Core - Telco Cloud » avec des données
- [ ] **P2** : pare-feu phase 1 actif par Argo CD, `./network/tests/test-firewall.sh` sans écart, tests 5G toujours OK
- [ ] **P3** : recréation complète du labo chronométrée (k3d puis Argo CD)
- [ ] Une modification faite par **chaque** membre est passée par PR + CI + Argo CD

## 🎭 Répétition générale : dimanche 13 décembre
- [ ] Slice URLLC actif (UE en `10.46.x.x`)
- [ ] **P2** : pare-feu phase 2 actif, `test-firewall.sh` sans écart, démo « pod pirate et faux UE bloqués » prête
- [ ] Les 4 scénarios de `chaos.sh` répétés, temps de rétablissement notés
- [ ] Chiffres du test de charge relevés
- [ ] Démo complète jouée en **moins de 12 minutes**, deux fois
- [ ] **Vidéo de secours** enregistrée (OBS Studio)
- [ ] Recréation du labo testée une dernière fois, temps noté

**À partir du lundi 14 décembre** : plus aucune nouvelle fonctionnalité, seulement le rapport, les corrections et les répétitions. Soutenance : date à confirmer.

---

## 🎬 Scénario de la démo finale (environ 12 min)

**Préparation (30 min avant)**, sur le PC de démonstration : redémarrez Windows, lancez Docker Desktop, puis `.\infra\k3d\lab.ps1 start` (PowerShell). Attendez que les applications Argo CD soient `Synced` / `Healthy`, puis lancez `./infra/scripts/open-uis.sh` (Git Bash). Ouvrez Grafana (dashboard 5G, 15 dernières minutes), Argo CD, Whisker, et un terminal avec `kubectl -n open5gs get pods -w`.
**Si le PC de démonstration n'a que 8 Go** : fermez tout le reste (Teams, Discord, onglets inutiles). Gardez seulement Docker Desktop, un navigateur avec les interfaces et deux terminaux. Vérifiez la mémoire avec `docker stats --no-stream` avant de commencer.
Le slice URLLC est **désactivé** avant la démo : la PR « slice RAN » est ouverte, CI verte, **pas encore mergée**. Le cœur est déjà configuré pour le slice 2.

| Temps | Qui | Action | Message clé pour le jury |
|---|---|---|---|
| 0 à 1 min | P4 | Schéma d'architecture | « Git est la seule source de vérité » |
| 1 à 2 min | P3 | `kubectl get nodes` (les nœuds sont des conteneurs Docker), arbre des applications Argo CD (tout vert) | « Le labo se recrée en 2 commandes : k3d puis Argo CD » |
| 2 à 4 min | P1 | `./5g-ran/tests/test-ue.sh`, puis `nr-cli ... -e ps-list` | « Un téléphone simulé navigue à travers NOTRE cœur 5G » |
| 4 à 5 min | P5 | Dashboard Grafana : UE, sessions, latence, débit | « On voit ce que vit l'utilisateur » |
| 5 à 7 min | P1 + P4 | **Merge de la PR slice** → Argo CD crée `slice-urllc` → `test-ue.sh ueransim-urllc` (UE en 10.46.x.x) → panneau « sessions par slice » | « Un slice réseau ajouté par une Pull Request » |
| 7 à 8 min | P2 | `./network/tests/test-firewall.sh` + Whisker : pod pirate et faux UE bloqués, 5G intacte | « Zero trust : un téléphone compromis ne voit que son antenne » |
| 8 à 10 min | P3 + P5 | `chaos.sh kill-upf` → alerte `UeDataPlaneDown` → `recover-ran` ; puis `chaos.sh drift` → Argo CD corrige | « Self-healing + alertes automatiques » |
| 10 à 11 min | P1 + P5 | `load-test.sh 60` → courbes de débit et de CPU | « Comportement sous charge, mesuré » |
| 11 à 12 min | P4 | `git revert` de la PR slice → le slice disparaît ; conclusion | « Rollback en une commande, traçabilité totale » |

**Plan B** : en cas de panne pendant la démo, passez sur la vidéo de secours sans vous excuser. Après la démo, recréez le labo : `lab.ps1 delete`, `lab.ps1 start -Cni calico`, puis `install-argocd.sh`.

---

## ❓ Questions probables du jury
| Question | Éléments de réponse |
|---|---|
| Pourquoi Docker + k3d en local, et pas un Kubernetes managé dans le cloud ? | Le SCTP (interface N2) et les interfaces TUN demandent l'accès au noyau des nœuds : dans k3d, les nœuds sont des conteneurs qui partagent le noyau WSL2, où l'on charge les modules. Coût nul, labo recréé en quelques minutes, et c'est du Kubernetes standard : le même code GitOps marcherait sur un cluster cloud |
| Pourquoi des conteneurs plutôt que des VM ? | Plus léger sur des PC de 8 Go (pas de VM complète par membre), le même labo sur tous les PC en une commande, recréation rapide. Un plan B en VM était prêt si le SCTP n'était pas passé dans Docker |
| Pourquoi Calico comme CNI ? | SCTP pris en charge, règles de pare-feu par protocole et par port, visualisation des flux (Whisker), plus léger que Cilium sur des PC de 8 Go |
| Différence plan de contrôle / plan usager ? | AMF/SMF = contrôle (signalisation) ; UPF = données. Séparés (CUPS) : on peut placer l'UPF près des utilisateurs (edge). Montré par `kill-amf` |
| Qu'est-ce qu'un slice ? | Un réseau logique dédié (S-NSSAI = SST + SD) sur la même infrastructure ; ici un sous-réseau, un DNN et une interface UPF dédiés |
| Pourquoi pas d'auto-scaling automatique (HPA) ? | Les NF 5G ont un état (sessions, associations SCTP/PFCP) ; le scaling se fait par ajout d'instances/slices maîtrisé par GitOps |
| Pourquoi GitOps (pull) plutôt qu'une CI qui déploie (push) ? | Pas d'identifiants du cluster dans GitHub ; le cluster local n'est pas exposé ; détection et correction de la dérive (self-heal) ; historique et rollback par Git |
| Et la sécurité ? | Pare-feu Calico « zero trust » en 2 phases et testé automatiquement, API Kubernetes du labo publiée seulement sur le PC (`127.0.0.1`, pas sur le Wi-Fi), RBAC minimal de l'exporter, conteneurs non-root, aucun secret dans Git (scan Trivy bloquant), Trivy épinglé après l'attaque supply-chain de mars 2026 |
| Quelles sont les limites ? | Radio simulée (UERANSIM), clés de test, un seul PC (les nœuds k3d partagent le même noyau), pas de haute disponibilité de MongoDB, pas de réseaux séparés par interface (Multus), le gNB simulé ne se reconnecte pas toujours seul |
| Comment passer en production ? | Vrais nœuds (serveurs ou VM) au lieu de conteneurs, UPF sur nœud dédié (DPDK/SR-IOV), réseaux séparés N2/N3/N6 (Multus), MongoDB répliqué, secrets externes (Vault/Sealed Secrets), vraie RAN |
