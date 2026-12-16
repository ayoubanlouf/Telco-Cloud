# Architecture du cœur 5G

## Schéma global

```mermaid
flowchart LR
  UE["UE (nr-ue, UERANSIM)"]
  GNB["gNB (nr-gnb, UERANSIM)"]
  AMF["AMF"]
  SMF["SMF"]
  UPF["UPF"]
  NRF["NRF"]
  AUSF["AUSF"]
  UDM["UDM"]
  UDR["UDR"]
  PCF["PCF"]
  NSSF["NSSF"]
  DB[("MongoDB")]
  DN["Réseau de données (Internet / serveur de test)"]

  UE -- "Radio (simulée)" --- GNB
  GNB -- "N2 NGAP / SCTP 38412" --- AMF
  GNB -- "N3 GTP-U / UDP 2152" --- UPF
  SMF -- "N4 PFCP / UDP 8805" --- UPF
  UPF -- "N6" --- DN
  UDR --- DB

  AMF --- SMF
  AMF --- AUSF
  AMF --- UDM
  AMF --- NSSF
  SMF --- PCF
  UDM --- UDR
  AUSF --- UDM
  SMF --- UDM

  NRF -. "SBI : enregistrement et découverte" .- AMF
  NRF -. .- SMF
  NRF -. .- UPF
  NRF -. .- AUSF
  NRF -. .- UDM
  NRF -. .- UDR
  NRF -. .- PCF
  NRF -. .- NSSF
```

## Interfaces

| Interface | Entre | Protocole | Port |
|---|---|---|---|
| N1 | UE et AMF | NAS, transporté dans N2 | — |
| N2 | gNB et AMF | NGAP / SCTP | 38412 |
| N3 | gNB et UPF | GTP-U / UDP | 2152 |
| N4 | SMF et UPF | PFCP / UDP | 8805 |
| N6 | UPF et réseau de données | IP | — |
| SBI | Entre les NF | HTTP/2, via le NRF | 7777 (Open5GS) |

## Flux d'enregistrement (Registration)

1. L'UE envoie une demande d'enregistrement à l'AMF via le gNB (N1 dans N2).
2. L'AMF demande l'authentification à l'AUSF, qui consulte l'UDM.
3. L'AMF récupère les slices autorisés auprès du NSSF.
4. L'AMF renvoie *Registration accept* à l'UE.

## Flux de session PDU

1. L'UE demande une session PDU via l'AMF.
2. L'AMF transmet la demande au SMF.
3. Le SMF attribue une adresse IP à l'UE, puis configure l'UPF via N4.
4. Le trafic de l'UE circule dans le tunnel GTP-U entre le gNB et l'UPF (N3), puis sort vers le réseau de données (N6).
