# Personne 2 : Réseau & Sécurité (SCTP dans Docker, CNI Calico, pare-feu, routage)

## 🎯 Ta mission
Construire et protéger les « routes » sur lesquelles circule la 5G : vérifier que **Docker transporte le SCTP**, installer le réseau des pods (**CNI Calico**), poser le **pare-feu entre pods** (NetworkPolicies) et **expliquer le routage** d'un paquet de bout en bout.
Tu **ne touches pas à la configuration 5G** : les valeurs Open5GS et UERANSIM appartiennent à la Personne 1. Tu lis ses ports et ses labels, et tu construis tes règles autour.

## 📦 Tes fichiers
| Fichier | Rôle |
|---|---|
| `calico/custom-resources.yaml` | Configuration de Calico : pool `10.42.0.0/16`, VXLAN, IP forwarding, Whisker |
| `calico/upstream/` | Manifestes officiels de Calico v3.33.1 (CRD, opérateur), copiés tels quels et vérifiés par la CI : le labo ne télécharge rien depuis GitHub |
| `../infra/k3d/cluster-calico.yaml` | Le cluster k3d sans flannel, pour Calico (avec la Personne 3) |
| `policies/00-allow-from-node.yaml` | Laisse passer les sondes de santé du kubelet (nœud → pods) |
| `policies/01-isolation-namespace.yaml` | **Phase 1** : le cœur 5G n'accepte que son namespace et Prometheus |
| `policies/strict/` | **Phase 2** « zero trust » : une règle par interface 5G |
| `tests/test-firewall.sh` | Teste automatiquement ce qui est OUVERT / BLOQUÉ (pod pirate, faux UE…) |
| `../gitops/bonus/45-network-policies.yaml` | Application Argo CD de tes règles (activée par une PR) |

## 🗺️ Le plan réseau (ta référence)
| Couche | Plage | Rôle |
|---|---|---|
| Windows → WSL2 | NAT géré par Windows | La petite VM Linux qui fait tourner Docker (noyau partagé) |
| Réseau Docker `k3d-telco` | `172.x.0.0/16`, choisi par Docker (`docker network inspect k3d-telco`) | Les nœuds k3d, qui sont des conteneurs |
| Pods | `10.42.0.0/16` | Une IP par pod, donnée par Calico |
| Services | `10.43.0.0/16` | Adresses virtuelles stables |
| UE slice 1 / slice 2 | `10.45.0.0/16` / `10.46.0.0/16` | Téléphones : IP données par le SMF, routées par l'UPF |

```
 UE ──UDP 4997──> gNB ──SCTP 38412 (N2)──> AMF ──TCP 7777 (SBI)──> NRF / SCP / SMF / UDM / UDR / PCF…
                   └──UDP 2152 (N3, GTP-U)──> UPF <──UDP 8805 (N4)── SMF
                                               └──NAT (N6)──> Internet
 Prometheus (ns monitoring) ──TCP 9090──> NF        UDR / PCF / SCP / WebUI ──TCP 27017──> MongoDB
```

**Matrice des flux** : la liste exacte de ce que le pare-feu doit laisser passer (labels vérifiés dans les charts).

| Interface | Source → destination (labels des pods) | Protocole / port | Service |
|---|---|---|---|
| Radio simulée | UE (`component=ues`) → gNB (`component=gnb`) | UDP 4997 | `ueransim-gnb` |
| **N2** | gNB → AMF (`name=amf`) | **SCTP 38412** | `open5gs-amf-ngap` |
| **N3** | gNB ↔ UPF (`name=upf`) | UDP 2152 (GTP-U) | `open5gs-upf-gtpu` |
| **N4** | SMF (`name=smf`) ↔ UPF | UDP 8805 (PFCP) | `open5gs-smf-pfcp`, `open5gs-upf-pfcp` |
| SBI | NF ↔ NF (`instance=open5gs`) | TCP 7777 (HTTP/2) | `open5gs-*-sbi` |
| Base d'abonnés | UDR, PCF, SCP, WebUI, populate → MongoDB (`name=mongodb`) | TCP 27017 | `open5gs-mongodb` |
| Métriques | Prometheus (namespace `monitoring`) → NF | TCP 9090 | `open5gs-*-metrics` |
| Sondes de santé | kubelet (IP du nœud, réseau Docker) → NF | TCP 7777 / 9999 / 27017 | — |
| **N6** | UPF → Internet | NAT (MASQUERADE) | — |

Les labels complets : `app.kubernetes.io/name` (ex. `amf`) + `app.kubernetes.io/instance` (`open5gs` ou `ueransim-gnb`). Vérifie-les avec `kubectl -n open5gs get pods --show-labels`.

## ✅ Definition of Done
- [ ] Test SCTP réussi dans Docker (porte n°1, 3 décembre)
- [ ] Calico sur k3d : `tigerastatus` OK, SCTP entre pods OK, la 5G fonctionne dessus
- [ ] `-Cni calico` devenu la valeur par défaut du labo (PR), le PC de démonstration recréé avec
- [ ] Phase 1 du pare-feu active par Argo CD ; `tests/test-firewall.sh` sans écart
- [ ] Phase 2 active ; 5G toujours OK ; démo « pod pirate et faux UE bloqués » prête
- [ ] Trafic 5G entre les 2 nœuds k3d vérifié et capturé
- [ ] Section « Architecture réseau et sécurité » du rapport

---

## Phase 0 (3 décembre) : le test décisif, le SCTP dans Docker
L'AMF a besoin du **SCTP**. Dans le noyau WSL2 qui fait tourner Docker Desktop (6.18.58.1 avec WSL 3.0.5), le SCTP est un **module** (`CONFIG_IP_SCTP=m`) : il faut le charger, puis tester entre deux conteneurs. Dans PowerShell, Docker Desktop lancé :
```powershell
wsl -d Ubuntu -u root modprobe sctp
docker network create sctp-test
docker run -d --rm --name sctp-srv --network sctp-test nicolaka/netshoot socat SCTP-LISTEN:38412,fork EXEC:cat
docker run --rm --network sctp-test nicolaka/netshoot sh -c "(echo SCTP-OK; sleep 1) | socat - SCTP:sctp-srv:38412"
docker rm -f sctp-srv
docker network rm sctp-test
```
- **`SCTP-OK` s'affiche** : porte n°1 validée, annonce-le à l'équipe.
- **« Protocol not supported »** : vérifie le module avec `wsl -d Ubuntu -u root lsmod`, puis recommence. Si ça échoue encore : **plan B** (`infra/plan-b-vm/README.md`).

---

## Phase 1 (4 au 6 décembre) : Calico sur k3d
Pourquoi Calico plutôt que flannel (CNI par défaut de k3s) ou Cilium :

| | flannel | **Calico** | Cilium |
|---|---|---|---|
| SCTP (N2) | oui (kube-proxy) | oui | support plus récent |
| Règles par protocole/port | via k3s (kube-router) | oui, + règles Calico avancées | oui, jusqu'à L7 |
| Visualisation des flux | non | **Whisker** | Hubble |
| RAM (PC de 8 Go) | très faible | faible | plus élevée |

### Étape 1 : créer le labo Calico
```powershell
.\infra\k3d\lab.ps1 delete
.\infra\k3d\lab.ps1 start -Cni calico
```
`delete` sert seulement si un labo flannel existe déjà. Le script crée le cluster à partir de `infra/k3d/cluster-calico.yaml` (flannel désactivé), installe Calico v3.33.1 depuis `calico/upstream` (CRD, opérateur, puis `calico/custom-resources.yaml`) et attend les nœuds.

**Réseau filtré** : le 3 décembre, ce labo s'est créé en 6 minutes sur un Wi-Fi qui coupe `curl` et `winget` vers GitHub : Docker et kubectl y passaient, et les manifestes de Calico sont lus dans `calico/upstream`. Si ton réseau bloque aussi les images `ghcr.io` de k3d : `infra/README.md`, étape 1 (`lab.ps1 images`).

> 💡 Pour le jury : `cluster-calico.yaml` active aussi l'API `MutatingAdmissionPolicy`, encore en bêta dans Kubernetes 1.35. Calico s'en sert pour compléter ses objets, par exemple la taille des blocs d'adresses d'un pool (`/26`). Sans elle, l'installation échoue.

### Étape 2 : vérifier
```powershell
kubectl get tigerastatus
kubectl get nodes
kubectl get pods -A -o wide
```
Attendu : `AVAILABLE = True` pour calico, goldmane et whisker ; nœuds `Ready` ; IP des pods en `10.42.x.x`.

### Étape 3 : le SCTP entre deux pods
```powershell
kubectl run sctp-srv --image=nicolaka/netshoot -- socat SCTP-LISTEN:38412,fork EXEC:cat
kubectl expose pod sctp-srv --port=38412 --protocol=SCTP
kubectl wait --for=condition=Ready pod/sctp-srv --timeout=300s
kubectl run sctp-cli --rm -i --restart=Never --pod-running-timeout=5m --image=nicolaka/netshoot -- sh -c "(echo SCTP-OK; sleep 1) | socat - SCTP:sctp-srv:38412"
kubectl delete pod sctp-srv
kubectl delete svc sctp-srv
```
Si `SCTP-OK` s'affiche, l'interface N2 passera par Calico et par un Service Kubernetes.

**Premier lancement** : chaque nœud télécharge d'abord l'image `netshoot` (166 Mo : entre 2 min et 2 min 30 s sur le Wi-Fi du test), d'où les délais de 5 minutes. Si `kubectl wait` expire ou si le client n'affiche rien, ce n'est pas forcément un échec du SCTP : attends que `kubectl get pod sctp-srv` montre `Running`, puis relance la commande `kubectl run sctp-cli ...`.

Testé le 3 décembre (labo k3d, Calico v3.33.1) : `SCTP-OK` entre deux pods du même nœud et entre les deux nœuds (tunnel VXLAN de Calico), par le Service comme vers l'IP du pod.

> 💡 Pour le jury : un Service traduit le SCTP comme le TCP. kube-proxy pose une règle iptables `-p sctp ... -j DNAT` vers l'IP du pod ; avant `kubectl delete svc`, elle se voit avec `docker exec k3d-telco-server-0 sh -c "iptables-save -t nat 2>/dev/null | grep sctp"`.

### Étape 4 : la 5G sur Calico
Installe le cœur et la RAN (`5g-core/README.md` étape 3, `5g-ran/README.md` étape 2), puis lance `./5g-ran/tests/test-ue.sh` dans Git Bash. S'il est vert, Calico est validé pour N2, N3 et N6.

### Étape 5 : livrer
Pull Request qui met `calico` comme valeur par défaut dans `infra/k3d/lab.ps1` (`[string]$Cni = "calico"`) et `infra/k3d/lab.sh` (`CNI=calico`). Préviens la Personne 3 : le PC de démonstration est recréé avec Calico, et Argo CD redéploie tout.

---

## Phase 2 (7 au 9 décembre) : le pare-feu entre pods (NetworkPolicies)
Les 3 règles du jeu :
1. Un pod qu'**aucune** règle ne sélectionne accepte tout.
2. Dès qu'une règle le sélectionne, **seul ce qui est autorisé** passe.
3. Les règles **s'additionnent** : une règle large annule l'effet des règles fines. C'est pourquoi la phase 2 **remplace** la phase 1.

### Étape 6 : phase 1 sur ton labo
Dans Git Bash :
```bash
kubectl apply -k network/policies
./network/tests/test-firewall.sh       # phase 1 : le pod pirate est BLOQUÉ, le reste OUVERT
./5g-ran/tests/test-ue.sh              # la 5G marche toujours
```

### Étape 7 : activer par GitOps
```bash
git checkout -b feat/network-policies
git mv gitops/bonus/45-network-policies.yaml gitops/apps/45-network-policies.yaml
git commit -m "feat(network): pare-feu du cœur 5G, phase 1"
git push -u origin feat/network-policies
```
PR → CI verte → merge → Argo CD applique les règles sur le PC de démonstration.

### Étape 8 : phase 2 « zero trust » sur ton labo
1. Dans `network/policies/kustomization.yaml`, remplace la ligne `- 01-isolation-namespace.yaml` par `- strict`.
2. Applique et teste, dans Git Bash :
   ```bash
   kubectl -n open5gs delete networkpolicy open5gs-isolation   # Argo CD le fera tout seul (prune)
   kubectl apply -k network/policies
   ./network/tests/test-firewall.sh    # phase 2 : pirate ET faux UE sont BLOQUÉS
   ./5g-ran/tests/test-ue.sh
   ./5g-core/tests/check-core.sh
   ```
3. Si quelque chose casse, ouvre **Whisker** : `kubectl port-forward -n calico-system service/whisker 8443:8443`, puis `https://localhost:8443` (certificat auto-signé), ou `./infra/scripts/open-uis.sh`. Les flux refusés y apparaissent.

---

## Phase 3 (10 au 13 décembre) : phase 2 activée, trafic entre nœuds, routage, démo

### Étape 9 : activer la phase 2
Pull Request du changement de `kustomization.yaml`, **après** la PR du slice URLLC, pour que tes règles couvrent aussi son pod.

### Étape 10 : le trafic entre les 2 nœuds k3d
```powershell
kubectl -n open5gs get pods -o wide
kubectl debug node/k3d-telco-agent-0 -it --image=nicolaka/netshoot --profile=netadmin -- tcpdump -ni any udp port 4789 -c 10
```
La colonne `NODE` montre les fonctions réseau réparties sur `server-0` et `agent-0`. La capture montre le **VXLAN de Calico** (UDP 4789) qui transporte leur trafic entre les deux nœuds.
**La MTU tient** : réseau Docker 1500, moins 50 octets de VXLAN = 1450 pour les pods. Un paquet de téléphone de 1400 octets plus l'encapsulation GTP-U (environ 44 octets) fait 1444 : il passe sans fragmentation.
`kubectl debug node` laisse un pod `node-debugger-…` : supprime-le après usage (`kubectl get pods`, puis `kubectl delete pod <nom>`).

### Étape 11 : suivre un paquet de bout en bout (pour le rapport)
```powershell
kubectl -n open5gs get pods -o wide
kubectl -n open5gs debug -it <pod-ue> --image=nicolaka/netshoot --profile=netadmin -- traceroute -n -i uesimtun0 8.8.8.8
kubectl debug node/<noeud-du-gnb> -it --image=nicolaka/netshoot --profile=netadmin -- tcpdump -ni any udp port 2152 -c 10
kubectl debug node/<noeud-du-gnb> -it --image=nicolaka/netshoot --profile=netadmin -- tcpdump -ni any sctp -c 10
```
Remplace `<pod-ue>` par le pod `ueransim-gnb-ues-…` et `<noeud-du-gnb>` par le nœud du pod `ueransim-gnb-…` (colonne `NODE` de la 1re commande).
- `traceroute` : le 1er saut est `10.45.0.1`, l'UPF.
- `tcpdump` : le tunnel GTP-U (N3) et la signalisation SCTP (N2).

La règle NAT de l'UPF (N6), vue depuis un conteneur de débogage dans son pod (`<pod-upf>` : le pod `open5gs-upf-…`) :
```powershell
kubectl -n open5gs debug -it <pod-upf> --image=nicolaka/netshoot --profile=netadmin -- iptables -t nat -S POSTROUTING
```
Si la liste est vide, remplace `iptables` par `iptables-legacy` ou `iptables-nft`.

**La chaîne des NAT**, à expliquer au jury : UPF (`10.45.x.x` → IP du pod) → Calico (IP du pod → IP du nœud sur le réseau Docker) → Docker (→ WSL2) → Windows → ta box → Internet.

### Étape 12 : ta démo sécurité (2 minutes)
1. `./network/tests/test-firewall.sh` : le pod pirate et le faux téléphone sont **bloqués**, les flux légitimes passent.
2. Whisker : les tentatives refusées s'affichent.
3. `./5g-ran/tests/test-ue.sh` : la 5G marche toujours. La sécurité n'a rien cassé.

Message pour le jury : « Zero trust : chaque interface 5G n'est ouverte qu'à qui en a besoin. Un téléphone compromis ne voit que son antenne. »

---

## Semaine du 14 décembre : rapport
Ta section « Architecture réseau et sécurité » : les couches réseau (Windows, WSL2, Docker, pods), le test SCTP dans Docker, le choix du CNI (tableau ci-dessus), la matrice des flux, les deux phases du pare-feu et les résultats de `test-firewall.sh`, le trafic entre nœuds et le calcul de MTU, la chaîne des NAT. Limites : un seul PC (pas de cluster réparti entre machines), pas de réseaux séparés par interface (Multus/VLAN).

## 🛠️ Dépannage
| Symptôme | Cause / solution |
|---|---|
| Test SCTP : « Protocol not supported » | Module non chargé : `wsl -d Ubuntu -u root modprobe sctp`. Échec persistant : plan B (`infra/plan-b-vm`) |
| Test SCTP réussi en phase 0, mais échec à l'étape 3 | Vérifie d'abord que `kubectl get pod sctp-srv` montre `Running` (au premier lancement, l'image met du temps à arriver), puis relance le client. Si ça échoue encore, le Service (kube-proxy) ne traduit pas le SCTP sur ce noyau : refais le test vers l'IP du pod (`kubectl get pod sctp-srv -o wide`) ; si ça passe, vois avec la Personne 1 un Service headless pour l'AMF ; sinon, plan B |
| Nœuds `NotReady` après `start -Cni calico` | Calico démarre : `kubectl get tigerastatus`, `kubectl -n calico-system get pods` |
| `no matches for kind "MutatingAdmissionPolicy"` pendant `start -Cni calico` | Il manque à l'API server les deux options `--kube-apiserver-arg` de `infra/k3d/cluster-calico.yaml` (cluster créé avant elles, ou version de k3s changée) : `lab.ps1 delete`, puis `start -Cni calico` |
| « Calico vX.Y.Z is not in the repo » | La version demandée n'a pas de dossier dans `calico/upstream` : ajoute-la avec `update.sh` (voir `calico/upstream/README.md`) |
| Pods bloqués en `ContainerCreating` | CNI pas prêt : `kubectl -n calico-system logs ds/calico-node -c calico-node` |
| Des NF passent `NotReady` après tes règles | Sondes du kubelet bloquées : `kubectl -n open5gs get networkpolicy allow-probes-from-node` |
| 5G cassée en phase 2 | Regarde Whisker. Retour arrière : `git revert` + Argo CD, ou `kubectl delete -k network/policies/strict` sur ton labo |
| « Unable to use a TTY » dans Git Bash | Lance les commandes `-it` (`kubectl debug`, `exec -it`) dans PowerShell |
