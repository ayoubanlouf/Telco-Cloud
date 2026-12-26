# Personne 1 : 5G Core & Telecom, partie 2 : RAN simulée (UERANSIM), tests, slicing

## 🎯 Ta mission
Simuler l'**antenne (gNB)** et les **téléphones (UE)** avec UERANSIM, prouver que la 5G fonctionne de bout en bout (ping, débit), puis mettre en place le **slice 2 URLLC** et les tests de charge de la démo.
C'est la suite de [5g-core/README.md](../5g-core/README.md) (partie 1 : le cœur) : le tableau « Contrat d'interface » de ce guide est ta référence.

## 📦 Tes fichiers
| Fichier | Rôle |
|---|---|
| `values-ueransim.yaml` | gNB + 2 UE du slice 1 (chart Gradiant) |
| `slice-urllc/` | gNB + 2 UE du slice 2 (manifests Kubernetes écrits par nous) |
| `tests/test-ue.sh` | Test de bout en bout : NG Setup, enregistrement, ping, débit |
| `tests/load-test.sh` | Génération de trafic pour la démo « charge » |

Chart utilisé : `oci://registry-1.docker.io/gradiantcharts/ueransim-gnb`, **version 0.2.6** (UERANSIM 3.2.6).
Il crée le Deployment `ueransim-gnb` (antenne) et le Deployment `ueransim-gnb-ues` (téléphones, conteneur `ues`).

## 🧠 Comment ça marche
```
Pod ueransim-gnb-ues                 Pod ueransim-gnb               Cœur 5G
 UE 1 (uesimtun0) ┐  radio simulée    gNB ──N2 (SCTP)──────────────> AMF
 UE 2 (uesimtun1) ┘ ───UDP 4997────>      ──N3 (GTP-U)─────────────> UPF ──> Internet
```
Chaque UE enregistré obtient une session PDU et une **interface tunnel** `uesimtunX` : tout ce qui passe par cette interface traverse vraiment le réseau 5G.
L'IMSI d'un UE = MCC (`999`) + MNC (`70`) + MSISDN (`0000000001`) = `999700000000001`. Il doit exister dans la base d'abonnés du cœur (`populate` dans `5g-core/values-open5gs.yaml`).

## ✅ Definition of Done (étapes Trello)
- [ ] **6** : dans ta VM, le gNB fait son « NG Setup », les 2 UE ont une IP `10.45.x.x` et `test-ue.sh` est vert
- [ ] **11 (porte n°2)** : la même chose sur le cluster commun
- [ ] **12** : la RAN est déployée **uniquement** par Argo CD
- [ ] **15** : des UE ajoutés par Pull Request
- [ ] **18** : slice URLLC (UE en `10.46.x.x`) et test de charge mesurés
- [ ] **24** : section « RAN, slicing et tests » du rapport, avec captures

---

## Étape 6 (suite) : la RAN dans ta VM

### 6.4 Installer l'antenne et 2 téléphones
Le cœur tourne déjà (`5g-core/README.md`, 6.1 à 6.3). Dans la même VM :
```bash
cd ~/telco-cloud-5g
helm install ueransim-gnb oci://registry-1.docker.io/gradiantcharts/ueransim-gnb --version 0.2.6 -n open5gs -f 5g-ran/values-ueransim.yaml
kubectl -n open5gs get pods -w
```
Ctrl+C quand les pods sont `Running`. **Le gNB est-il connecté à l'AMF ?**
```bash
kubectl -n open5gs logs deploy/ueransim-gnb | grep -i "NG Setup"
```
Attendu : `NG Setup procedure is successful`. **Les UE sont-ils enregistrés ?**
```bash
kubectl -n open5gs logs deploy/ueransim-gnb-ues -c ues | grep -E "Registration|PDU Session|TUN"
kubectl -n open5gs exec deploy/ueransim-gnb-ues -c ues -- ip -br addr show
kubectl -n open5gs exec deploy/ueransim-gnb-ues -c ues -- ping -I uesimtun0 -c 4 8.8.8.8
```
🎉 **Si ce ping passe, la 5G marche.**

### 6.5 Lancer le test complet
```bash
./5g-ran/tests/test-ue.sh
```

### 6.6 Explorer les UE avec `nr-cli` (très utile pour la démo)
Entre dans le conteneur des téléphones :
```bash
kubectl -n open5gs exec -it deploy/ueransim-gnb-ues -c ues -- bash
```
puis, dans le conteneur :
```bash
nr-cli --dump                                        # liste des UE : imsi-999700000000001 ...
nr-cli imsi-999700000000001 -e status                # état : RM-REGISTERED, CM-CONNECTED...
nr-cli imsi-999700000000001 -e ps-list               # sessions PDU (IP, DNN, slice)
nr-cli imsi-999700000000001 -e "deregister normal"   # l'UE quitte le réseau (visible dans Grafana)
exit
```

---

## Étape 11 : la RAN sur le cluster commun
Sur l'EC2, après le cœur :
```bash
cd ~/telco-cloud-5g
helm install ueransim-gnb oci://registry-1.docker.io/gradiantcharts/ueransim-gnb --version 0.2.6 -n open5gs -f 5g-ran/values-ueransim.yaml
./5g-ran/tests/test-ue.sh
```
Attends que les pods soient `Running` avant de lancer le test. Vert = **porte n°2**.

## Étape 12 : passer la main à Argo CD
La Personne 4 supprime l'installation manuelle, puis Argo CD la remplace (voir `5g-core/README.md`, étape 12). **Toute modification passe ensuite par une Pull Request.**

---

## Étape 15 : plus d'UE par une Pull Request
Pour passer de 2 à 5 UE, il faut **dans la même PR** :
1. dans `5g-core/values-open5gs.yaml` : ajouter les abonnés `999700000000003` à `999700000000005` dans `populate.initCommands` ;
2. dans `5g-ran/values-ueransim.yaml` : `ues.count: 5`.

Après la fusion, sur l'EC2, relance la création des abonnés (elle n'a lieu qu'au démarrage du pod), puis vérifie :
```bash
kubectl -n open5gs rollout restart deploy/open5gs-populate
./infra/scripts/chaos.sh recover-ran
./5g-ran/tests/test-ue.sh
```
**Pour le rapport** : copie les lignes de logs gNB/UE qui correspondent à chaque étape du schéma de séquence de `5g-core/README.md`.

---

## Étape 18 : slice URLLC et test de charge

### PR n°2 : « on allume le slice 2 »
**Pré-requis** : la PR n°1 (le cœur, `5g-core/README.md`, étape 18) est fusionnée et vérifiée. Dans Git Bash :
```bash
cd ~/Telco-Cloud && git checkout main && git pull
git checkout -b feature/slice-urllc-ran
git mv gitops/bonus/35-slice-urllc.yaml gitops/apps/
git commit -m "feat(ran): activer le slice URLLC (gNB + 2 UE)"
git push -u origin feature/slice-urllc-ran
```
Après la fusion, Argo CD crée le pod `ueransim-urllc` (conteneurs `gnodeb` + `ues`). Sur l'EC2 :
```bash
./5g-ran/tests/test-ue.sh ueransim-urllc
```
Attendu : des UE en `10.46.x.x`, ping OK.

Pourquoi des manifests « maison » pour ce slice ? Le chart ne permet qu'un seul slice par gNB et fixe l'identifiant de cellule. Notre gNB a un identifiant différent (`nci 0x000000200`) et partage le pod avec ses UE (lien radio sur `127.0.0.1`).

Pour **retirer** le slice : bouton **Revert** sur la PR (ou `git revert` du commit) → Argo CD supprime le pod.

**Avant la démo**, retire-le ainsi, puis refais la même PR dans une nouvelle branche (`feature/slice-demo`) : ouverte, CI verte, **pas fusionnée**. Elle se fusionne devant le jury.

### Test de charge, avec la Personne 5
Sur l'EC2 :
```bash
./5g-ran/tests/load-test.sh 120
```
Pendant 2 minutes, regardez ensemble dans Grafana : débit UPF (N3), latence des UE (objectif : moins de 100 ms vers Internet), CPU des NF. Notez les chiffres maximum pour le rapport.

---

## 🛠️ Dépannage (lire les logs gNB et UE)
| Message / symptôme | Cause / solution |
|---|---|
| gNB : erreur de connexion SCTP | AMF pas prêt, ou module `sctp` non chargé (`lsmod \| grep sctp`) : relance `ansible-playbook site.yml` |
| gNB : NG Setup failure | PLMN, TAC ou slice du gNB ≠ ceux de l'AMF : compare avec le contrat d'interface |
| UE : aucune cellule trouvée | gNB pas démarré : `./infra/scripts/chaos.sh recover-ran` |
| UE : échec d'authentification / « MAC failure » | IMSI absent de la base ou K/OPc différents : WebUI + logs `open5gs-populate` |
| UE : « PDU Session Establishment Reject » | DNN ou slice non autorisé pour cet abonné, ou SMF sans sous-réseau pour ce DNN |
| Interface `uesimtun0` présente mais ping KO | Teste la passerelle : `ping -I uesimtun0 10.45.0.1`. Si OK → NAT de l'UPF ; si KO → PFCP/GTP (logs SMF/UPF) |
| Plus aucun UE après une modification du cœur ou un redémarrage | `./infra/scripts/chaos.sh recover-ran` |
