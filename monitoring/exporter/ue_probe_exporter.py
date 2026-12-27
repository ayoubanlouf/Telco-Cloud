#!/usr/bin/env python3
"""UE probe exporter - Personne 5 (Observabilité).

Mesure la qualité de service vue par les téléphones simulés (UERANSIM) :
  * latence (RTT) et perte de paquets : ping à travers chaque interface tunnel uesimtunX ;
  * débit TCP montant / descendant : iperf3 vers un serveur du cluster (optionnel).
Les résultats sont exposés au format Prometheus sur http://<pod>:9200/metrics.

Principe : les interfaces tunnel 5G n'existent QUE dans le réseau des pods UE.
Le script liste donc les pods UE (label app.kubernetes.io/component=ues) et exécute
les mesures DANS ces pods via l'API Kubernetes (équivalent de « kubectl exec »).

Développement sur votre machine (utilise ~/.kube/config, une seule série de mesures) :
    pip install -r requirements.txt
    python ue_probe_exporter.py --once
"""

import argparse
import ast
import json
import logging
import os
import re
import socket
import time

from kubernetes import client, config
from kubernetes.stream import stream
from prometheus_client import Counter, Gauge, start_http_server

# --- Configuration (variables d'environnement, voir monitoring/manifests/ue-probe-exporter.yaml) ---
NAMESPACE = os.getenv("UE_NAMESPACE", "open5gs")
LABEL_SELECTOR = os.getenv("UE_LABEL_SELECTOR", "app.kubernetes.io/component=ues")
CONTAINER = os.getenv("UE_CONTAINER", "ues") or None
PING_TARGETS = [t.strip() for t in os.getenv("PING_TARGETS", "8.8.8.8").split(",") if t.strip()]
PING_COUNT = int(os.getenv("PING_COUNT", "5"))
INTERVAL = int(os.getenv("PROBE_INTERVAL_SECONDS", "15"))
PORT = int(os.getenv("EXPORTER_PORT", "9200"))
IPERF_SERVER = os.getenv("IPERF_SERVER", "")
IPERF_EVERY = max(1, int(os.getenv("IPERF_EVERY_N_CYCLES", "8")))
IPERF_DURATION = int(os.getenv("IPERF_DURATION_SECONDS", "5"))
EXEC_TIMEOUT = int(os.getenv("EXEC_TIMEOUT_SECONDS", "60"))

# --- Métriques exposées ---
# Remarque : on utilise le label "ue_pod" (et pas "pod") car Prometheus ajoute déjà
# un label "pod" désignant le pod de l'exporter lui-même.
PING_LABELS = ["ue_pod", "interface", "target"]
UP = Gauge("ue_probe_up", "1 si le ping à travers l'interface UE obtient une réponse, sinon 0", PING_LABELS)
RTT_AVG = Gauge("ue_probe_rtt_avg_ms", "Latence moyenne aller-retour (ms)", PING_LABELS)
RTT_MIN = Gauge("ue_probe_rtt_min_ms", "Latence minimale aller-retour (ms)", PING_LABELS)
RTT_MAX = Gauge("ue_probe_rtt_max_ms", "Latence maximale aller-retour (ms)", PING_LABELS)
LOSS = Gauge("ue_probe_packet_loss_ratio", "Perte de paquets (0 = aucune, 1 = totale)", PING_LABELS)
SESSIONS = Gauge("ue_probe_pdu_sessions", "Interfaces uesimtun actives (sessions PDU) dans le pod UE", ["ue_pod"])
THROUGHPUT = Gauge(
    "ue_probe_throughput_mbps", "Débit TCP mesuré par iperf3 (Mbit/s)", ["ue_pod", "interface", "direction"]
)
ERRORS = Counter("ue_probe_errors_total", "Erreurs rencontrées pendant les mesures", ["stage"])
LAST_RUN = Gauge("ue_probe_last_run_timestamp_seconds", "Fin de la dernière série de mesures (timestamp Unix)")

IFACE_RE = re.compile(r"^\d+:\s+(uesimtun\d+)\s+inet\s+([\d.]+)/", re.MULTILINE)
LOSS_RE = re.compile(r"([\d.]+)% packet loss")
RTT_RE = re.compile(r"=\s*([\d.]+)/([\d.]+)/([\d.]+)")


# ---------------------------------------------------------------------------
# Analyse des sorties de commandes (fonctions pures, faciles à tester)
# ---------------------------------------------------------------------------
def parse_interfaces(output):
    """Liste [(interface, ip)] des tunnels UE, depuis la sortie de `ip -o -4 addr show`."""
    return IFACE_RE.findall(output)


def parse_ping(output):
    """(perte 0..1, rtt_min, rtt_avg, rtt_max) depuis la sortie de ping ; RTT = None sans réponse."""
    loss_match = LOSS_RE.search(output)
    loss = float(loss_match.group(1)) / 100 if loss_match else 1.0
    rtt_match = RTT_RE.search(output)
    if rtt_match:
        rtt_min, rtt_avg, rtt_max = (float(v) for v in rtt_match.groups())
        return loss, rtt_min, rtt_avg, rtt_max
    return loss, None, None, None


def parse_iperf(output):
    """Extract throughput in Mbps from JSON or Python-literal iperf3 output."""
    if output is None:
        return None

    if isinstance(output, dict):
        data = output
    else:
        raw = str(output).strip()
        start = raw.find("{")

        if start < 0:
            logging.warning("iperf3: no result object found")
            return None

        candidate = raw[start:]

        try:
            data, _ = json.JSONDecoder().raw_decode(candidate)
        except json.JSONDecodeError as json_error:
            # Some exec paths return a Python dictionary representation.
            # literal_eval safely parses literals without executing code.
            closing = candidate.rfind("}")
            if closing < 0:
                logging.warning("iperf3: incomplete result: %s", json_error)
                return None

            try:
                data = ast.literal_eval(candidate[:closing + 1])
            except (ValueError, SyntaxError) as literal_error:
                logging.warning(
                    "iperf3: neither valid JSON nor Python literal: "
                    "JSON=%s; literal=%s; output_tail=%r",
                    json_error,
                    literal_error,
                    raw[-250:],
                )
                return None

    if not isinstance(data, dict):
        return None

    if data.get("error"):
        logging.warning("iperf3 reported an error: %s", data["error"])
        return None

    end = data.get("end")
    if not isinstance(end, dict):
        logging.warning("iperf3 result has no valid end summary")
        return None

    for summary_name in ("sum_received", "sum_sent", "sum"):
        summary = end.get(summary_name)

        if not isinstance(summary, dict):
            continue

        try:
            mbps = float(summary["bits_per_second"]) / 1_000_000
        except (KeyError, TypeError, ValueError):
            continue

        if mbps > 0:
            return mbps

    logging.warning(
        "iperf3: no throughput value found; end keys=%s",
        list(end.keys()),
    )
    return None


def kube_exec(api, pod_name, command):
    """Équivalent de `kubectl exec <pod> -c <conteneur> -- <command>` ; renvoie stdout + stderr."""
    return stream(
        api.connect_get_namespaced_pod_exec,
        pod_name,
        NAMESPACE,
        command=command,
        container=CONTAINER,
        stderr=True,
        stdin=False,
        stdout=True,
        tty=False,
        _request_timeout=EXEC_TIMEOUT,
    )


def has_iperf(api, pod_name):
    try:
        return "iperf3" in kube_exec(api, pod_name, ["sh", "-c", "command -v iperf3 || true"])
    except Exception as exc:  # pylint: disable=broad-except
        logging.warning("%s : impossible de vérifier iperf3 (%s)", pod_name, exc)
        return False


def resolve(host):
    try:
        return socket.gethostbyname(host)
    except OSError as exc:
        ERRORS.labels(stage="dns").inc()
        logging.warning("Serveur iperf3 %s introuvable : %s", host, exc)
        return ""


def probe_pod(api, pod_name, iperf_ip):
    """Mesure tous les UE d'un pod. iperf_ip vide = pas de test de débit à ce cycle."""
    result = {"ue_pod": pod_name, "sessions": 0, "ping": [], "iperf": []}
    try:
        interfaces = parse_interfaces(kube_exec(api, pod_name, ["ip", "-o", "-4", "addr", "show"]))
    except Exception as exc:  # pylint: disable=broad-except
        ERRORS.labels(stage="exec").inc()
        logging.warning("%s : exec impossible (%s)", pod_name, exc)
        return result
    result["sessions"] = len(interfaces)

    for iface, ue_ip in interfaces:
        for target in PING_TARGETS:
            cmd = ["ping", "-I", iface, "-c", str(PING_COUNT), "-W", "2", "-q", target]
            try:
                loss, rtt_min, rtt_avg, rtt_max = parse_ping(kube_exec(api, pod_name, cmd))
            except Exception as exc:  # pylint: disable=broad-except
                ERRORS.labels(stage="ping").inc()
                logging.warning("%s/%s : ping impossible (%s)", pod_name, iface, exc)
                continue
            result["ping"].append(
                {"interface": iface, "target": target, "loss": loss,
                 "rtt_min": rtt_min, "rtt_avg": rtt_avg, "rtt_max": rtt_max}
            )

        if iperf_ip:
            for direction, extra in (("uplink", []), ("downlink", ["-R"])):
                cmd = ["iperf3", "-c", iperf_ip, "-B", ue_ip, "-t", str(IPERF_DURATION), "-J", *extra]
                mbps = None

                for attempt in range(3):
                    try:
                        output = kube_exec(api, pod_name, cmd)
                        mbps = parse_iperf(output)
                    except Exception as exc:  # pylint: disable=broad-except
                        logging.warning("%s/%s %s : iPerf3 impossible (%s)",
                                        pod_name, iface, direction, exc)
                        break

                    if mbps is not None:
                        break

                    busy = "server is busy running a test" in output.lower()
                    if busy and attempt < 2:
                        delay = 2 * (attempt + 1)
                        logging.warning(
                            "%s/%s %s : serveur iPerf3 occupé, nouvel essai dans %ss",
                            pod_name, iface, direction, delay
                        )
                        time.sleep(delay)
                        continue

                    break

                if mbps is None:
                    ERRORS.labels(stage="iperf").inc()
                else:
                    result["iperf"].append({
                        "interface": iface,
                        "direction": direction,
                        "mbps": mbps
                    })
    return result


def run_cycle(core_api, exec_api, iperf_cycle, iperf_cache):
    try:
        pods = core_api.list_namespaced_pod(NAMESPACE, label_selector=LABEL_SELECTOR).items
    except Exception as exc:  # pylint: disable=broad-except
        ERRORS.labels(stage="list_pods").inc()
        logging.error("Impossible de lister les pods UE : %s", exc)
        return []

    running = [p.metadata.name for p in pods if p.status.phase == "Running"]
    for name in list(iperf_cache):  # oublie les pods disparus
        if name not in running:
            del iperf_cache[name]

    iperf_ip = resolve(IPERF_SERVER) if (IPERF_SERVER and iperf_cycle) else ""
    results = []
    for name in running:
        if iperf_ip and name not in iperf_cache:
            iperf_cache[name] = has_iperf(exec_api, name)
        results.append(probe_pod(exec_api, name, iperf_ip if iperf_cache.get(name) else ""))

    for res in results:
        oks = sum(1 for p in res["ping"] if p["loss"] < 1.0)
        logging.info("%s : %d session(s) PDU, ping OK %d/%d, iperf %s",
                     res["ue_pod"], res["sessions"], oks, len(res["ping"]),
                     ", ".join(f"{i['interface']} {i['direction']} {i['mbps']:.1f} Mb/s" for i in res["iperf"]) or "-")
    if not running:
        logging.warning("Aucun pod UE en cours d'exécution (namespace=%s, selector=%s)", NAMESPACE, LABEL_SELECTOR)
    return results


def publish(results, iperf_cycle):
    """Remplace les valeurs exposées par celles du dernier cycle."""
    for gauge in (UP, RTT_AVG, RTT_MIN, RTT_MAX, LOSS, SESSIONS):
        gauge.clear()
    if iperf_cycle:
        THROUGHPUT.clear()
    for res in results:
        SESSIONS.labels(ue_pod=res["ue_pod"]).set(res["sessions"])
        for p in res["ping"]:
            labels = {"ue_pod": res["ue_pod"], "interface": p["interface"], "target": p["target"]}
            UP.labels(**labels).set(1 if p["loss"] < 1.0 else 0)
            LOSS.labels(**labels).set(p["loss"])
            if p["rtt_avg"] is not None:
                RTT_MIN.labels(**labels).set(p["rtt_min"])
                RTT_AVG.labels(**labels).set(p["rtt_avg"])
                RTT_MAX.labels(**labels).set(p["rtt_max"])
        for i in res["iperf"]:
            THROUGHPUT.labels(ue_pod=res["ue_pod"], interface=i["interface"], direction=i["direction"]).set(i["mbps"])
    LAST_RUN.set_to_current_time()


def main():
    parser = argparse.ArgumentParser(description="Mesures de qualité de service des UE 5G pour Prometheus")
    parser.add_argument("--once", action="store_true",
                        help="une seule série de mesures, affichée à l'écran (développement)")
    args = parser.parse_args()
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")

    try:
        config.load_incluster_config()       # dans le cluster : compte de service du pod
    except config.ConfigException:
        config.load_kube_config()            # sur votre machine : ~/.kube/config
    core_api = client.CoreV1Api()
    exec_api = client.CoreV1Api(api_client=client.ApiClient())  # client séparé pour les exec

    if not args.once:
        start_http_server(PORT)
        logging.info("Exporter démarré sur :%d (namespace=%s, selector=%s, cibles=%s)",
                     PORT, NAMESPACE, LABEL_SELECTOR, ",".join(PING_TARGETS))

    iperf_cache = {}
    cycle = 0
    while True:
        started = time.time()
        iperf_cycle = args.once or cycle % IPERF_EVERY == 0
        results = run_cycle(core_api, exec_api, iperf_cycle, iperf_cache)
        publish(results, iperf_cycle)
        if args.once:
            print(json.dumps(results, indent=2, ensure_ascii=False))
            return
        cycle += 1
        time.sleep(max(1.0, INTERVAL - (time.time() - started)))


if __name__ == "__main__":
    main()
