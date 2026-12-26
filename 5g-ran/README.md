# Personne 1 : 5G Core & Telecom, partie 2 : RAN simulée (UERANSIM), tests, slicing

## 🎯 Ta mission
Simuler l'**antenne (gNB)** et les **téléphones (UE)** avec UERANSIM, prouver que la 5G fonctionne de bout en bout (ping, débit), puis mettre en place le **slice 2 URLLC** et les tests de charge de la démo.
C'est la suite de `5g-core/README.md` (partie 1 : le cœur) : le tableau « Contrat d'interface » de ce guide est ta référence.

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

## ✅ Definition of Done
- [ ] Le gNB fait son « NG Setup » avec l'AMF
- [ ] Les 2 UE sont enregistrés, ont une IP `10.45.x.x` et pinguent Internet
- [ ] `tests/test-ue.sh` entièrement vert
- [ ] Phase 2 : sur le PC de démonstration, déploiement **uniquement** par Argo CD
- [ ] Phase 3 : slice URLLC (UE en `10.46.x.x`) et test de charge prêts pour la démo
- [ ] Semaine du 14 décembre : section « RAN, slicing et tests » dans le rapport, avec captures

---

## Phase 1 (3 au 6 décembre) : MVP (un UE ping Internet)

### Étape 1 : environnement
Le même labo que le cœur 5G (`5g-core/README.md`, étapes 1 et 3) : le cœur et la RAN tiennent ensemble. Comme dans la partie 1 : `grep` et scripts `.sh` dans **Git Bash**, commandes `-it` dans **PowerShell**.

### Étape 2 : déployer UERANSIM
Depuis la racine du repo :
```powershell
helm install ueransim-gnb oci://registry-1.docker.io/gradiantcharts/ueransim-gnb --version 0.2.6 -n open5gs -f 5g-ran/values-ueransim.yaml
kubectl -n open5gs get pods -w
```

### Étape 3 : le gNB est-il connecté à l'AMF ?
Dans Git Bash :
```bash
kubectl -n open5gs logs deploy/ueransim-gnb | grep -i "NG Setup"
# attendu : NG Setup procedure is successful
```

### Étape 4 : les UE sont-ils enregistrés ?
Dans Git Bash :
```bash
kubectl -n open5gs logs deploy/ueransim-gnb-ues -c ues | grep -E "Registration|PDU Session|TUN"
kubectl -n open5gs exec deploy/ueransim-gnb-ues -c ues -- ip -br addr show     # uesimtun0, uesimtun1
kubectl -n open5gs exec deploy/ueransim-gnb-ues -c ues -- ping -I uesimtun0 -c 4 8.8.8.8
```
🎉 **Si ce ping passe, le MVP du projet est atteint.** Prévenez toute l'équipe.

### Étape 5 : le test automatique
Dans Git Bash :
```bash
./5g-ran/tests/test-ue.sh
```

### Étape 6 : explorer les UE avec `nr-cli` (très utile pour la démo)
Dans PowerShell (commande interactive), puis dans le conteneur :
```bash
kubectl -n open5gs exec -it deploy/ueransim-gnb-ues -c ues -- bash
nr-cli --dump                                  # liste des UE : imsi-999700000000001 ...
nr-cli imsi-999700000000001 -e status          # état : RM-REGISTERED, CM-CONNECTED...
nr-cli imsi-999700000000001 -e ps-list         # sessions PDU (IP, DNN, slice)
nr-cli imsi-999700000000001 -e "deregister normal"   # l'UE quitte le réseau (visible dans Grafana)
exit
```

---

## Phase 2 (7 au 9 décembre) : GitOps, flux et montée en charge

### Étape 7 : passer la main à Argo CD
Sur le PC de démonstration, quand Argo CD y est installé : `helm uninstall ueransim-gnb -n open5gs` (seulement si la RAN y avait été installée à la main). Argo CD redéploie depuis Git (application `ueransim-gnb`).
**Toute modification passe ensuite par une Pull Request.**

### Étape 8 : plus d'UE par une Pull Request
Pour passer de 2 à 5 UE, il faut **dans la même PR** :
1. Dans `5g-core/values-open5gs.yaml` : ajouter les abonnés `999700000000003` à `005` dans `populate.initCommands`.
2. Dans `values-ueransim.yaml` : `ues.count: 5`.

Après le merge : `kubectl -n open5gs rollout restart deploy/open5gs-populate` (les abonnés ne sont créés qu'au démarrage du pod), puis vérifie avec `test-ue.sh`.

### Étape 9 : documenter (pour le rapport)
Copie les lignes de logs gNB/UE qui correspondent à chaque étape du schéma de séquence de `5g-core/README.md`.

---

## Phase 3 (10 au 13 décembre) : slice URLLC et tests de charge

### Étape 10 : PR n°2 « on allume le slice 2 »
**Pré-requis** : la PR n°1 (cœur configuré pour le slice 2, `5g-core/README.md` étape 10) est mergée et vérifiée.
```bash
git checkout -b feat/slice-urllc-ran
git mv gitops/bonus/35-slice-urllc.yaml gitops/apps/35-slice-urllc.yaml
git commit -m "feat(ran): activer le slice URLLC (gNB + 2 UE)"
git push -u origin feat/slice-urllc-ran
```
PR → CI verte → merge → Argo CD crée le pod `ueransim-urllc` (conteneurs `gnodeb` + `ues`). Puis, dans Git Bash :
```bash
./5g-ran/tests/test-ue.sh ueransim-urllc     # attendu : UE en 10.46.x.x, ping OK
```
Pourquoi des manifests « maison » pour ce slice ? Le chart ne permet qu'un seul slice par gNB et fixe l'identifiant de cellule. Notre gNB a un identifiant différent (`nci 0x000000200`) et partage le pod avec ses UE (lien radio sur `127.0.0.1`).

Pour **retirer** le slice (démo de rollback) : `git revert` du commit → Argo CD supprime le pod.

### Étape 11 : test de charge
Dans Git Bash :
```bash
./5g-ran/tests/load-test.sh 120
```
Pendant 2 minutes, regarde avec la Personne 5 dans Grafana : débit UPF (N3), latence des UE, CPU des NF. Note les chiffres maximum pour le rapport.

---

## 🛠️ Dépannage (lire les logs gNB et UE)
| Message / symptôme | Cause / solution |
|---|---|
| gNB : erreur de connexion SCTP | AMF pas prêt, ou module `sctp` non chargé : relance `.\infra\k3d\lab.ps1 start` (vérification : `wsl -d Ubuntu -u root lsmod`) |
| gNB : NG Setup failure | PLMN, TAC ou slice du gNB ≠ ceux de l'AMF : compare avec le contrat d'interface |
| UE : aucune cellule trouvée | gNB pas démarré : `./infra/scripts/chaos.sh recover-ran` |
| UE : échec d'authentification / « MAC failure » | IMSI absent de la base ou K/OPc différents : WebUI + logs `open5gs-populate` |
| UE : « PDU Session Establishment Reject » | DNN ou slice non autorisé pour cet abonné, ou SMF sans sous-réseau pour ce DNN |
| Interface `uesimtun0` présente mais ping KO | Teste la passerelle : `ping -I uesimtun0 10.45.0.1`. Si OK → NAT de l'UPF ; si KO → PFCP/GTP (logs SMF/UPF) |
| Plus aucun UE après une modification du cœur | L'AMF a redémarré : `./infra/scripts/chaos.sh recover-ran` |
| « Unable to use a TTY » dans Git Bash | Lance les commandes `-it` (étape 6) dans PowerShell |
