# Personne 2 : Réseau & Sécurité (Calico, SCTP, pare-feu, ufw, captures)

## 🎯 Ta mission
Construire et protéger les « routes » sur lesquelles circule la 5G : installer le réseau des pods (**CNI Calico**), prouver que le **SCTP** passe, poser le **pare-feu entre pods** (NetworkPolicies), protéger la machine (**ufw**) et **expliquer le trajet** d'un paquet de bout en bout.
Tu **ne touches pas à la configuration 5G** : les valeurs Open5GS et UERANSIM appartiennent à la Personne 1. Tu lis ses ports et ses labels, et tu construis tes règles autour.

## 📦 Tes fichiers
| Fichier | Rôle |
|---|---|
| `calico/custom-resources.yaml` | Configuration de Calico : pool `10.42.0.0/16`, VXLAN, choix automatique de l'interface réseau, Whisker |
| `calico/upstream/` | Manifestes officiels de Calico v3.33.1, copiés tels quels et vérifiés par la CI |
| `../infra/plan-b-vm/ansible/group_vars/all.yml` | La ligne `k3s_cni` : ton choix de la porte n°1 (avec la Personne 3) |
| `policies/00-allow-from-node.yaml` | Laisse passer les sondes de santé du kubelet (nœud → pods) |
| `policies/01-isolation-namespace.yaml` | **Phase 1** : le cœur 5G n'accepte que son namespace et Prometheus |
| `policies/strict/` | **Phase 2** « zero trust » : une règle par interface 5G, plus la sortie des téléphones et de l'UPF |
| `tests/test-firewall.sh` | Teste automatiquement ce qui est OUVERT ou BLOQUÉ (pod pirate, faux UE…) |
| `../gitops/bonus/45-network-policies.yaml` | Application Argo CD de tes règles, activée par une PR |

## ✅ Definition of Done (étapes Trello)
- [ ] **5** : `SCTP-OK` s'affiche dans ta VM et le ping passe par la 5G
- [ ] **9 (porte n°1)** : la PR `k3s_cni: calico` est fusionnée, ou l'équipe garde `flannel`
- [ ] **11** : `SCTP-OK` sur le cluster commun
- [ ] **16** : pare-feu phase 1 actif par PR sans casser la 5G ; phase 2 validée dans ta VM
- [ ] **19** : `test-firewall.sh` sans écart en phase 2, `ufw` actif avec le port 22 ouvert, captures rangées
- [ ] **24** : ta section « Réseau et sécurité » du rapport

## 🗺️ Le plan réseau (ta référence)
| Couche | Plage | Rôle |
|---|---|---|
| La machine (VM ou EC2) | VM : `multipass list` ; EC2 : son IP privée | Le nœud k3s |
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
| Sondes de santé | kubelet (IP du nœud) → NF | TCP 7777 / 9999 / 27017 | — |
| **N6** | UPF → Internet, **aucune adresse privée** | NAT (MASQUERADE) | — |
| DNS | UE, UPF → CoreDNS (namespace `kube-system`) | UDP et TCP 53 | `kube-dns` |
| Mesure de débit | UPF → iperf3 (namespace `monitoring`) | TCP 5201 | `iperf3` |

Les labels complets : `app.kubernetes.io/name` (ex. `amf`) + `app.kubernetes.io/instance` (`open5gs` ou `ueransim-gnb`). Vérifie-les avec `kubectl -n open5gs get pods --show-labels`.

> ⚠️ **Si la Personne 1 garde sa branche `feature/5g-core`**, tes règles ne correspondent plus : elle installe la 5G dans le namespace `5g-core`, et son MongoDB n'a pas ces labels (la phase 2 couperait la base). Choisissez une seule version avant l'étape 16.

---

## Étape 5 : ta VM, Calico, le test SCTP et une mini 5G

### 5.1 La VM avec Calico
Suis [infra/plan-b-vm/README.md](../infra/plan-b-vm/README.md), parties 1 à 4, **avec** la ligne `sed` qui passe `k3s_cni` à `calico`. Puis, dans la VM :
```bash
kubectl get nodes ; kubectl get tigerastatus ; lsmod | grep sctp
```
Attendu : un nœud `Ready`, `AVAILABLE = True` pour calico, goldmane et whisker (attends 1 à 2 minutes si besoin), et une ligne `sctp`.

Calico choisit seul son interface réseau : `canReach: "8.8.8.8"` prend celle qui mène à Internet, qu'elle s'appelle `eth0`, `enp0s3` ou `ens5` (AWS).

### 5.2 Le test SCTP
```bash
kubectl run sctp-srv --image=nicolaka/netshoot -- socat SCTP-LISTEN:38412,fork EXEC:cat
kubectl expose pod sctp-srv --port=38412 --protocol=SCTP
kubectl wait --for=condition=Ready pod/sctp-srv --timeout=300s
```
La première fois, l'image `netshoot` (166 Mo) met quelques minutes à arriver. Puis, **seule dans son bloc** (elle avalerait les lignes collées à sa suite) :
```bash
kubectl run sctp-cli --rm -i --restart=Never --pod-running-timeout=5m --image=nicolaka/netshoot -- sh -c "(echo SCTP-OK; sleep 1) | socat - SCTP:sctp-srv:38412"
```
**`SCTP-OK` s'affiche** : l'interface N2 passera par Calico et par un Service Kubernetes. Fais une capture d'écran pour le rapport, puis nettoie :
```bash
kubectl delete pod/sctp-srv svc/sctp-srv
```

> 💡 Pour le jury : un Service traduit le SCTP comme le TCP. Avant le nettoyage, la règle de kube-proxy se voit avec `sudo iptables-save -t nat | grep sctp`.

### 5.3 La mini 5G
```bash
cd ~/telco-cloud-5g && kubectl apply -k infra/k8s
helm install open5gs oci://registry-1.docker.io/gradiantcharts/open5gs --version 2.4.1 -n open5gs -f 5g-core/values-open5gs.yaml
kubectl -n open5gs get pods -w
```
Quand tout est `Running` (2 à 5 minutes la première fois), Ctrl+C, puis la RAN :
```bash
helm install ueransim-gnb oci://registry-1.docker.io/gradiantcharts/ueransim-gnb --version 0.2.6 -n open5gs -f 5g-ran/values-ueransim.yaml
kubectl -n open5gs get pods -w
```
Même chose : attends `Running`, Ctrl+C, puis :
```bash
./5g-ran/tests/test-ue.sh
```
« La 5G fonctionne de bout en bout » : Calico est validé pour N2, N3 et N6, et ton étape 5 est finie.

---

## Étape 9 : la porte n°1, le choix du CNI
Le SCTP passe avec Calico ? Ouvre la Pull Request qui le met par défaut. Sur ton PC, dans Git Bash. Une seule fois, accepte l'invitation de la Personne 4, présente-toi à Git, puis copie le repo de l'équipe :
```bash
git config --global user.name "<Prénom Nom>"
git config --global user.email "<adresse du compte GitHub>"
```
```bash
cd ~ && git clone https://github.com/ayoubanlouf/Telco-Cloud.git
```
Puis la modification :
```bash
cd ~/Telco-Cloud && git checkout main && git pull
git checkout -b feature/cni-calico
sed -i 's/^k3s_cni: flannel/k3s_cni: calico/' infra/plan-b-vm/ansible/group_vars/all.yml
git add infra network && git commit -m "feat(network): k3s_cni calico, test SCTP OK"
git push -u origin feature/cni-calico
```
Le fichier `all.yml` n'est pas encore dans le repo ? La Personne 4 doit d'abord importer le projet (étape 8). En attendant, avance dans ta VM : 16.1 et 16.3 ne dépendent de personne.

Git affiche un lien : ouvre-le, clique sur **Create pull request** et colle ta capture `SCTP-OK`. La Personne 4 fusionne, la Personne 3 installe le cluster commun avec ce choix.

Le test SCTP échoue encore après une VM neuve ? L'équipe garde `flannel` : il transporte aussi le SCTP, et k3s y applique les NetworkPolicies. Tu perds Whisker, et il faudra revalider la phase 2 du pare-feu avec lui.

Pourquoi Calico plutôt que flannel ou Cilium :

| | flannel | **Calico** | Cilium |
|---|---|---|---|
| SCTP (N2) | oui (kube-proxy) | oui | support plus récent |
| Règles par protocole/port | via k3s (kube-router) | oui, + règles Calico avancées | oui, jusqu'à L7 |
| Visualisation des flux | non | **Whisker** | Hubble |
| RAM (VM de 4 Go) | très faible | faible | plus élevée |

---

## Étape 11 : le SCTP sur le cluster commun
Connecte-toi (`ssh telco`, voir [infra/README.md](../infra/README.md), « Se connecter »), puis refais exactement le test 5.2. Fais une capture d'écran : c'est ta preuve pour la porte n°2.

---

## Étape 16 : le pare-feu entre pods
Les 3 règles du jeu :
1. Un pod qu'**aucune** règle ne sélectionne accepte tout.
2. Dès qu'une règle le sélectionne, **seul ce qui est autorisé** passe.
3. Les règles **s'additionnent** : une règle large annule l'effet des règles fines. C'est pourquoi la phase 2 **remplace** la phase 1.

### 16.1 Phase 1 dans ta VM
```bash
cd ~/telco-cloud-5g && kubectl apply -k network/policies
./network/tests/test-firewall.sh ; ./5g-ran/tests/test-ue.sh
```
Attendu : « 0 écart(s) » (le pod pirate est BLOQUÉ, le reste OUVERT) et la 5G toujours OK.

### 16.2 Phase 1 sur le cluster commun, par Pull Request
Sur ton PC, dans Git Bash, une fois Argo CD en place (étape 12) :
```bash
cd ~/Telco-Cloud && git checkout main && git pull
git checkout -b feature/pare-feu-phase-1
git mv gitops/bonus/45-network-policies.yaml gitops/apps/
git commit -m "feat(network): pare-feu du coeur 5G, phase 1"
git push -u origin feature/pare-feu-phase-1
```
Après la fusion, Argo CD applique les règles en 3 minutes environ. Vérifie sur l'EC2 :
```bash
cd ~/telco-cloud-5g && git pull
kubectl -n argocd get application network-policies
./network/tests/test-firewall.sh ; ./5g-ran/tests/test-ue.sh
```

### 16.3 Phase 2 « zero trust » dans ta VM
```bash
cd ~/telco-cloud-5g
sed -i 's/^  - 01-isolation-namespace.yaml/  - strict/' network/policies/kustomization.yaml
kubectl -n open5gs delete networkpolicy open5gs-isolation
kubectl apply -k network/policies
./network/tests/test-firewall.sh ; ./5g-ran/tests/test-ue.sh
```
Attendu : « 0 écart(s) », cette fois avec le pirate **et** le faux UE BLOQUÉS.

**Whisker** montre les flux autorisés et refusés. Dans la VM :
```bash
ADDRESS=0.0.0.0 ./infra/scripts/open-uis.sh
```
Ouvre l'adresse « Calico Whisker » affichée (certificat auto-signé : accepte l'avertissement), puis relance `test-firewall.sh` dans une 2e fenêtre : les tentatives du pirate apparaissent en refusé.

---

## Étape 19 : phase 2 pour tous, ufw et captures

### 19.1 La Pull Request de la phase 2
Sur ton PC, dans Git Bash :
```bash
cd ~/Telco-Cloud && git checkout main && git pull
git checkout -b feature/pare-feu-phase-2
sed -i 's/^  - 01-isolation-namespace.yaml/  - strict/' network/policies/kustomization.yaml
git commit -am "feat(network): pare-feu phase 2, une regle par interface 5G"
git push -u origin feature/pare-feu-phase-2
```
Après la fusion, Argo CD retire l'ancienne règle et ajoute les nouvelles. Sur l'EC2 : `./network/tests/test-firewall.sh ; ./5g-ran/tests/test-ue.sh`.

### 19.1 bis La sortie de l'UPF
Un téléphone ne sort pas avec son adresse : l'UPF la remplace par la sienne (NAT). Pour le pare-feu, un téléphone passé par le tunnel **est** donc l'UPF. Or `sbi.yaml` ouvre le port 7777 à tous les pods du cœur, UPF compris : par ce chemin, un téléphone compromis pouvait joindre l'AMF ou l'UDR.

`strict/upf-egress.yaml` ferme ce passage : l'UPF sort vers Internet, mais vers aucune adresse privée. Il garde quatre exceptions, dont il a besoin : les antennes, le SMF, le DNS et le serveur `iperf3`.

Dans ta VM, avec la phase 2 active :
```bash
cd ~/telco-cloud-5g && kubectl apply -k network/policies ; ./network/tests/test-firewall.sh ; ./5g-ran/tests/test-ue.sh
```
Attendu : « 7 test(s) conforme(s), 0 écart(s) » et la 5G toujours OK. Vérifie aussi que l'UPF **redémarre** avec la règle, car c'est à ce moment qu'il utilise le DNS :
```bash
./infra/scripts/chaos.sh kill-upf ; ./infra/scripts/chaos.sh recover-ran ; ./5g-ran/tests/test-ue.sh
```

**Ce qui reste ouvert** : le DNS et le port N4 du SMF (UDP 8805). L'UPF s'en sert, et le pare-feu ne distingue pas l'UPF d'un téléphone. Pour aller plus loin, il faudrait une interface réseau par rôle (Multus) ou un filtre dans l'UPF lui-même.

### 19.2 ufw : le pare-feu de la machine
Dans ta VM d'abord, puis sur l'EC2. k3s conseille plutôt de s'en passer ; comme il est dans notre cahier des charges, on ajoute les règles que k3s documente. Tout tient sur **une seule ligne** : le port 22 est ouvert **en premier**, et `ufw` ne s'active que si toutes les règles sont passées. Tu ne risques donc pas de perdre l'accès SSH :
```bash
sudo bash -c 'ufw allow 22/tcp && ufw allow 6443/tcp && ufw allow from 10.42.0.0/16 && ufw allow from 10.43.0.0/16 && ufw default allow routed && ufw --force enable && ufw status verbose'
```
Attendu : `Status: active`. Relancer la ligne ne change rien.

Dans ta VM seulement, ouvre aussi les pages web (sur l'EC2, elles passent par le tunnel SSH) :
```bash
sudo ufw allow 3000,8080,8443,9090,9093,9999/tcp
```
**Avant de fermer ta session**, vérifie qu'une 2e fenêtre se connecte encore, puis relance `test-ue.sh`. En cas de problème : `sudo ufw disable`.

Ces règles ne nomment aucune interface réseau : elles marchent telles quelles sur la VM et sur AWS. Les plages `10.42` et `10.43` sont les pods et les Services ; `allow routed` laisse passer le trafic que la machine relaie pour eux.

### 19.3 Les captures pour le rapport
Le chemin d'un paquet de téléphone :
```bash
POD=$(kubectl -n open5gs get pod -o name | grep gnb-ues | head -1)
kubectl -n open5gs debug --attach "$POD" --image=nicolaka/netshoot --profile=netadmin -- sh -c "sleep 3; traceroute -n -w 1 -i uesimtun0 8.8.8.8" | tee ~/capture-trajet.txt
```
Le 1er saut est `10.45.0.1`, l'UPF : le paquet est bien passé par la 5G.

Les interfaces N3 (tunnel GTP-U) et N2 (SCTP), pendant qu'un téléphone envoie des pings, en une seule ligne :
```bash
kubectl -n open5gs exec deploy/ueransim-gnb-ues -c ues -- ping -I uesimtun0 -c 60 8.8.8.8 > /dev/null & sudo timeout 30 tcpdump -lni any udp port 2152 -c 10 | tee ~/capture-n3-gtpu.txt; sudo timeout 60 tcpdump -lni any sctp -c 4 | tee ~/capture-n2-sctp.txt
```
Aucun paquet N3 au bout de 30 secondes ? Les téléphones ont perdu leur session, par exemple après un redémarrage du SMF : lance `./infra/scripts/chaos.sh recover-ran`, puis recommence.

La règle NAT de l'UPF (N6) :
```bash
POD=$(kubectl -n open5gs get pod -o name | grep open5gs-upf | head -1)
kubectl -n open5gs debug --attach "$POD" --image=nicolaka/netshoot --profile=netadmin -- sh -c "sleep 3; iptables -t nat -S POSTROUTING" | tee ~/capture-n6-nat.txt
```
Si la liste est vide, remplace `iptables` par `iptables-legacy` ou `iptables-nft`.

Récupère les fichiers sur ton PC, dans PowerShell pour la VM ou dans Git Bash pour l'EC2 :
```powershell
multipass transfer k3s-server:/home/ubuntu/capture-trajet.txt k3s-server:/home/ubuntu/capture-n6-nat.txt k3s-server:/home/ubuntu/capture-n3-gtpu.txt k3s-server:/home/ubuntu/capture-n2-sctp.txt .
```
```bash
scp 'telco:capture-*.txt' .
```
Masque les adresses publiques, puis range les fichiers dans `docs/captures/`, sous le nom `reseau-<sujet>.txt`.

**La chaîne des NAT**, à expliquer au jury : UPF (`10.45.x.x` → IP du pod) → Calico (IP du pod → IP de la machine) → AWS (IP privée → IP publique) → Internet. Dans ta VM, les deux derniers sauts sont Windows, puis ta box.

**La MTU tient** : un paquet de téléphone de 1400 octets, plus l'encapsulation GTP-U (environ 44 octets), fait 1444 octets. Les pods ont au moins 1450 : il passe sans fragmentation.

**Tailscale** (VPN) est facultatif : seulement s'il faut relier plusieurs machines. C'est la première chose à couper si l'équipe est en retard.

---

## 🎬 Ta démo sécurité (2 minutes)
1. `./network/tests/test-firewall.sh` : le pod pirate et le faux téléphone sont **bloqués**, les flux légitimes passent.
2. Whisker : les tentatives refusées s'affichent.
3. `./5g-ran/tests/test-ue.sh` : la 5G marche toujours. La sécurité n'a rien cassé.

Message pour le jury : « Zero trust : chaque interface 5G n'est ouverte qu'à qui en a besoin. Un téléphone compromis ne voit que son antenne et, par le tunnel, Internet. »

## 📝 Ta section du rapport
Le plan réseau et la matrice des flux ; le test SCTP et le choix du CNI ; les deux phases du pare-feu et les résultats de `test-firewall.sh` ; `ufw` ; les captures N2, N3 et `traceroute` ; la chaîne des NAT et la MTU. Limites : un seul nœud, pas de réseaux séparés par interface (Multus/VLAN), donc le port N4 du SMF reste joignable depuis l'UPF.

## 🛠️ Dépannage
| Symptôme | Cause / solution |
|---|---|
| Le client SCTP n'affiche rien | Attends que `kubectl get pod sctp-srv` montre `Running`, puis relance `kubectl run sctp-cli …` |
| « Protocol not supported » | Module non chargé : `sudo modprobe sctp`. S'il est introuvable, relance `ansible-playbook site.yml` |
| Le SCTP échoue par le Service | Refais le test vers l'IP du pod (`kubectl get pod sctp-srv -o wide`). S'il passe, vois avec la Personne 1 un Service headless pour l'AMF |
| Nœud `NotReady`, pods en `ContainerCreating` | Calico démarre : `kubectl get tigerastatus`, puis `kubectl -n calico-system logs ds/calico-node -c calico-node` |
| `test-firewall.sh` : « Namespace « … » absent » | `kubectl apply -k infra/k8s` |
| `test-firewall.sh` : « FERMÉ » au lieu d'« OUVERT » | La 5G n'est pas installée ou pas prête : `./5g-core/tests/check-core.sh` |
| Des NF passent `NotReady` après tes règles | Sondes du kubelet bloquées : `kubectl -n open5gs get networkpolicy allow-probes-from-node` |
| 5G cassée en phase 2 | Regarde Whisker. Retour arrière : `git revert` + Argo CD, ou `kubectl delete -k network/policies/strict` dans ta VM |
| L'UPF plante au démarrage après la phase 2 (`ogs_pfcp_context_parse_config: Assertion ... failed`) | Il n'atteint pas le DNS, où il cherche son propre nom : garde la règle DNS de `policies/strict/upf-egress.yaml` |
| Débit `iperf3` vide, alors que le ping des téléphones passe | `policies/strict/upf-egress.yaml` n'autorise que le pod `iperf3` du namespace `monitoring`. Un serveur lancé sur la machine elle-même n'est plus joignable depuis un téléphone |
| `ufw: command not found` | L'installation d'`iptables-persistent` l'a retiré : les deux sont incompatibles. Préviens l'équipe, lance `sudo apt-get install -y ufw` (il retire `iptables-persistent`), puis tout de suite la ligne du 19.2 |
| Pages web de la VM bloquées après `ufw` | Il manque la règle des ports web (19.2) |
| Plus d'accès SSH après `ufw` | La règle du port 22 manquait. Dans ta VM : `multipass restore`, ou une VM neuve. Sur l'EC2 : la Personne 3 restaure la dernière image |
