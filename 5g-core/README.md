# Personne 1 : 5G Core & Telecom, partie 1 : le cœur (Open5GS)

## 🎯 Ta mission
Déployer et configurer le **cœur 5G** (toutes les fonctions réseau + la base des abonnés), le faire fonctionner avec la RAN simulée, créer l'**EC2 du cluster commun**, puis ajouter un **2ᵉ slice (URLLC)**.
Ton travail continue dans [5g-ran/README.md](../5g-ran/README.md) (partie 2 : la RAN, les tests et les slices). La Personne 2 (Réseau & Sécurité) construit le pare-feu autour de tes ports et de tes labels : préviens la Personne 2 avant de les changer.

## 🧠 Ce que tu déploies
| NF | Rôle | Interface clé |
|---|---|---|
| **AMF** | Accueille les gNB et les téléphones (enregistrement, mobilité) | N2 (NGAP / **SCTP** 38412) |
| **SMF** | Crée les sessions PDU, donne l'IP aux UE, pilote l'UPF | N4 (PFCP 8805) |
| **UPF** | Fait passer les données des UE vers Internet | N3 (GTP-U 2152), N6 |
| **NRF / SCP** | Annuaire des NF / routage des messages entre NF | SBI (HTTP/2 7777) |
| **AUSF / UDM / UDR** | Authentification et données d'abonnés | SBI |
| **PCF** | Règles de qualité de service | SBI |
| **NSSF** | Sélection du slice | SBI |
| **MongoDB** | Base des abonnés (StatefulSet `open5gs-mongodb`) | 27017 |
| **WebUI** | Interface web de gestion des abonnés | 9999 |

## 📦 Tes fichiers
| Fichier | Rôle |
|---|---|
| `values-open5gs.yaml` | Configuration principale (5G SA, slice 1, abonnés) |
| `values-metrics.yaml` | ServiceMonitors pour Prometheus (préparé avec la Personne 5) |
| `values-slice-urllc.yaml` | Ajout du slice 2 URLLC (étape 18) |
| `tests/check-core.sh` | Vérification automatique de la santé du cœur |

Chart utilisé : `oci://registry-1.docker.io/gradiantcharts/open5gs`, **version 2.4.1** (Open5GS 2.8.0).

## 🤝 Contrat d'interface (RAN, réseau, supervision)
| Paramètre | Valeur |
|---|---|
| Service AMF (N2) | `open5gs-amf-ngap`, port 38412/SCTP, namespace `open5gs` |
| PLMN | MCC `999` / MNC `70` (réseau de test) |
| TAC | `1` |
| Slice 1 (eMBB) | SST 1, SD `0x111111`, DNN `internet` → UE en `10.45.0.0/16` |
| Slice 2 (URLLC) | SST 2, SD `0x222222`, DNN `urllc` → UE en `10.46.0.0/16` |
| Abonnés | `999700000000001`-`002` (slice 1), `999700000000011`-`012` (slice 2) |
| K / OPc | `465B5CE8B199B49FAA5F0A2EE238A6BC` / `E8ED289DEBA952E4283B54E88E6183CA` (valeurs de **test**) |

**Toute modification de ce tableau = prévenir la Personne 2 (ses règles de pare-feu en dépendent) + Pull Request relue.**

> ⚠️ **La branche `feature/5g-core` du repo** contient une autre version du cœur : namespace `5g-core`, PLMN 001/01, un MongoDB à part. Les deux versions marchent séparément, pas mélangées. Les tests, le pare-feu, le dashboard, les alertes et le slice URLLC de ce projet sont écrits pour la version de ce tableau. Le plus court est de la garder ; sinon, il faut adapter tous ces fichiers avec les Personnes 2 et 5.

## ✅ Definition of Done (étapes Trello)
- [ ] **6** : `check-core.sh` vert, abonnés visibles dans la WebUI, un UE en `10.45.x.x` qui ping Internet
- [ ] **9bis** : l'EC2 est créée, toute l'équipe s'y connecte en SSH
- [ ] **11 (porte n°2)** : la 5G passe sur le cluster commun
- [ ] **12** : le cœur est déployé **uniquement** par Argo CD
- [ ] **15** : flux d'enregistrement documentés, UE ajoutés par PR
- [ ] **18** : slice URLLC actif (UE en `10.46.x.x`), test de charge mesuré
- [ ] **24** : section « Architecture du cœur 5G + flux d'enregistrement » du rapport

---

## Étape 6 : la 5G dans ta VM

### 6.1 Ta VM et ta configuration
Suis [infra/plan-b-vm/README.md](../infra/plan-b-vm/README.md), parties 1 à 4. Garde `flannel` tant que la porte n°1 n'est pas passée. Ansible charge aussi les modules dont tu as besoin : `sctp` pour l'AMF, `tun` pour l'UPF et les UE. Toutes les commandes suivantes se lancent **dans la VM**.

Puis lis `values-open5gs.yaml` (15 min) : chaque bloc est commenté. Repère le PLMN, le slice, le DNN et la liste des abonnés.

### 6.2 Installer le cœur
```bash
cd ~/telco-cloud-5g && kubectl apply -k infra/k8s
helm install open5gs oci://registry-1.docker.io/gradiantcharts/open5gs --version 2.4.1 -n open5gs -f 5g-core/values-open5gs.yaml
kubectl -n open5gs get pods -w
```
Compte 2 à 5 min la première fois (téléchargement des images), puis Ctrl+C quand tout est `Running`.
> On n'utilise **pas** `values-metrics.yaml` ici : il a besoin de Prometheus, absent de ta VM. Argo CD l'ajoute sur le cluster commun.

### 6.3 Vérifier le cœur et les abonnés
```bash
./5g-core/tests/check-core.sh
```
Les logs à connaître (Ctrl+C pour sortir de `-f`) :
```bash
kubectl -n open5gs logs deploy/open5gs-nrf | grep -i "registered"   # NF inscrites dans l'annuaire
kubectl -n open5gs logs deploy/open5gs-populate -c init             # création des abonnés
kubectl -n open5gs logs deploy/open5gs-amf -f                       # gNB et UE qui arrivent
```

La WebUI des abonnés :
```bash
ADDRESS=0.0.0.0 ./infra/scripts/open-uis.sh
```
Ouvre l'adresse « Open5GS WebUI » affichée, connecte-toi avec `admin` / `1423`, et ouvre la fiche d'un abonné (slice, DNN, débits AMBR). Ctrl+C dans la VM pour fermer.

### 6.4 à 6.6 L'antenne et les téléphones
Installe la RAN avec [5g-ran/README.md](../5g-ran/README.md), étapes 6.4 à 6.6. Suis les logs de l'AMF et du SMF pendant qu'un UE s'enregistre : c'est la base de ton explication au jury.

### 6.7 Les métriques de tes NF
```bash
kubectl -n open5gs port-forward svc/open5gs-amf-metrics 9090:9090 > /dev/null &
sleep 3
curl -s localhost:9090/metrics | grep -E '^(gnb|ran_ue|amf_session) '
kill %1
```
Attendu avec la RAN active : `gnb 1`, `ran_ue 2`. Ce sont les métriques que la Personne 5 affiche dans Grafana.

---

## Étape 9bis : l'EC2 du cluster commun
Tout est dans [infra/README.md](../infra/README.md), « Étape 9bis » et « Se connecter » : création de l'instance (Ubuntu 24.04, x86, 8 Go, port 22 seulement), puis ajout de la clé publique de chacun. La Personne 3 l'installe ensuite avec Ansible (étape 10).

---

## Étape 11 : le cœur sur le cluster commun
Sur l'EC2 (`ssh telco`), une fois k3s installé :
```bash
cd ~/telco-cloud-5g && git pull && kubectl apply -k infra/k8s
helm install open5gs oci://registry-1.docker.io/gradiantcharts/open5gs --version 2.4.1 -n open5gs -f 5g-core/values-open5gs.yaml
kubectl -n open5gs get pods -w
```
Installe ensuite la RAN (`5g-ran/README.md`, étape 11), puis :
```bash
./5g-core/tests/check-core.sh ; ./5g-ran/tests/test-ue.sh
```
Les deux verts : c'est la **porte n°2**. Pas d'Argo CD avant.

---

## Étape 12 : passer la main à Argo CD
La Personne 4 lance la bascule ([gitops/README.md](../gitops/README.md), étape 12) : tes installations manuelles sont supprimées, puis Argo CD redéploie tout depuis Git, avec `values-metrics.yaml` en plus. Quand les applications sont `Healthy`, vérifie sur l'EC2 :
```bash
./5g-core/tests/check-core.sh ; ./5g-ran/tests/test-ue.sh
```
**À partir de maintenant, toute modification passe par une Pull Request** sur `5g-core/`.

Exercice : passe `amf.config.logLevel: debug` par une PR, observe la synchronisation dans Argo CD, puis reviens en arrière avec `git revert`.

---

## Étape 15 : documenter les flux
Avec les logs AMF/SMF/UE, complète ce schéma (Mermaid, affiché directement par GitHub) :
```mermaid
sequenceDiagram
  participant UE
  participant gNB
  participant AMF
  participant AUSF as AUSF/UDM/UDR
  participant SMF
  participant UPF
  UE->>gNB: Registration Request (IMSI chiffré : SUCI)
  gNB->>AMF: NGAP Initial UE Message (N2, SCTP)
  AMF->>AUSF: Authentification 5G-AKA
  AUSF-->>AMF: OK + clés
  AMF-->>UE: Registration Accept
  UE->>AMF: PDU Session Establishment (DNN internet, slice 1)
  AMF->>SMF: Création de la session
  SMF->>UPF: PFCP Session Establishment (N4)
  SMF-->>UE: IP 10.45.0.x
  UE->>UPF: Données (GTP-U, N3) puis Internet (N6)
```
L'ajout d'UE par Pull Request est dans `5g-ran/README.md`, étape 15.

---

## Étape 18 : le slice URLLC

### PR n°1 : « le cœur apprend le slice 2 »
Sur ton PC, dans Git Bash :
```bash
cd ~/Telco-Cloud && git checkout main && git pull
git checkout -b feature/slice-urllc-core
sed -i 's|# - $values/5g-core/values-slice-urllc.yaml|- $values/5g-core/values-slice-urllc.yaml|' gitops/apps/20-open5gs.yaml
git diff
```
`git diff` doit montrer une seule ligne modifiée, alignée avec les deux `- $values/…` du dessus (touche `q` pour sortir). Puis :
```bash
git commit -am "feat(core): slice URLLC (SST 2)"
git push -u origin feature/slice-urllc-core
```
PR → CI verte → relecture → fusion → Argo CD synchronise (l'AMF, le SMF, l'UPF et le NSSF redémarrent).

Puis, sur l'EC2, ajoute les nouveaux abonnés, reconnecte la RAN et vérifie :
```bash
cd ~/telco-cloud-5g && git pull
kubectl -n open5gs rollout restart deploy/open5gs-populate
./infra/scripts/chaos.sh recover-ran
kubectl -n open5gs logs deploy/open5gs-upf -c tun-create
./5g-ran/tests/test-ue.sh
```
Les logs de `tun-create` montrent deux interfaces, `ogstun` et `ogstun2` ; le slice 1 marche toujours.

La **PR n°2** (gNB + UE du slice 2) est dans `5g-ran/README.md`, étape 18. Si le pare-feu phase 2 est actif, la Personne 2 vérifie avec toi que le nouveau pod est couvert par ses règles.

### Montrer la différence entre les slices
- Dans la WebUI : les abonnés `...011` et `...012` sont sur SST 2 / DNN `urllc`.
- Dans Grafana (Personne 5) : panneau « Sessions PDU par slice ».
- Idée bonus : dans la WebUI, donne au slice URLLC un 5QI / des débits différents et mesure l'effet.

---

## 🛠️ Dépannage
| Symptôme | Cause / solution |
|---|---|
| Pod `open5gs-mongodb-0` en `CrashLoopBackOff`, logs « Illegal instruction » | Le CPU n'a pas AVX (exigé par MongoDB 5+). Ajoute dans `values-open5gs.yaml` : `mongodb: {image: {tag: "4.4"}}` (sur plusieurs lignes) |
| Pods `Pending` | Pas assez de RAM : `kubectl -n open5gs describe pod <pod>` et `free -h` |
| `open5gs-populate` en `Init:Error` | `kubectl -n open5gs logs deploy/open5gs-populate -c init` (MongoDB pas prêt ? commande mal écrite ?) |
| `upf` en erreur au démarrage | `kubectl -n open5gs logs deploy/open5gs-upf -c tun-create` : module `tun` chargé (`lsmod \| grep tun`) ? Sinon, relance `ansible-playbook site.yml` |
| Pas de « PFCP associated » dans le SMF | L'UPF n'est pas prêt ou n'est pas joignable : logs de `open5gs-upf` |
| L'AMF ne voit aucun gNB | Module `sctp` non chargé (`lsmod \| grep sctp`), ou le gNB pointe vers un mauvais nom de service |
| Après un changement de config, plus aucun UE | L'AMF a redémarré : `./infra/scripts/chaos.sh recover-ran` |
