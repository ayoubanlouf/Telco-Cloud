# Paramètres du cœur 5G

Ces valeurs sont communes à Open5GS, UERANSIM et MongoDB.
Toute modification doit être validée par le groupe et reportée ici.

| Paramètre | Valeur | Utilisé par |
|---|---|---|
| PLMN (MCC/MNC) | 001 / 01 | AMF, gNB, UE, MongoDB |
| TAC | 1 | AMF, gNB |
| DNN | internet | SMF, UPF, UE |
| Plage IP UE | 10.45.0.0/16 | UPF (interface ogstun) |
| Slice eMBB | SST=1 | NSSF, SMF, gNB, UE |
| Slice URLLC | SST=2 | NSSF, SMF, gNB, UE |
| Slice mMTC | SST=3 | NSSF, SMF, gNB, UE |
| Adresse AMF (N2) | nom du Service Kubernetes de l'AMF | gNB |
| Adresse UPF (N3) | nom du Service Kubernetes de l'UPF | gNB |
| IMSI de test | 001010000000001 | MongoDB, UE |

## Règles

- Les IMSI, clés K et OPc ne sont pas écrits ici. Ils seront stockés dans des Secrets Kubernetes.
- Le PLMN 001/01 correspond au préfixe 00101 de l'IMSI.
- Les adresses utilisent les noms DNS des Services Kubernetes, jamais des IP en dur.
