# AI Jobs Market sur MicroK8s

Projet fil rouge du cours de virtualisation et conteneurisation (TD406), réalisé en binôme par **Manal Oumlil** et **Cassandre Canvot**.

L'idée : monter un petit cluster Kubernetes (MicroK8s) avec 3 VM VirtualBox, puis y faire tourner un dashboard web qui analyse un fichier CSV sur le marché de l'emploi dans l'IA (1500 offres, 2025-2026). L'appli tourne en 2 copies, une sur chaque worker, pour continuer à répondre si un worker tombe.

![Architecture](https://img.shields.io/badge/cluster-1%20master%20%2B%202%20workers-44546A) ![MicroK8s](https://img.shields.io/badge/MicroK8s-1.35-orange) ![Python](https://img.shields.io/badge/Python-3.12-blue) ![Flask](https://img.shields.io/badge/Flask-3-lightgrey)

## Architecture

| VM VirtualBox | Hostname | IP fixe | Rôle |
| --- | --- | --- | --- |
| Ma VM | master-a | 192.168.56.10 | master (control plane, registre d'images, ingress) |
| VM2.0 | worker-a1 | 192.168.56.11 | worker (label `role=app-worker`) |
| worker-a2 (clone de VM2.0) | worker-a2 | 192.168.56.12 | worker (label `role=app-worker`) |

- Réseau NAT VirtualBox `k8s-net` (192.168.56.0/24), Ubuntu Server 24.04.
- Le PC accède au site par une redirection de port : `127.0.0.1:30080` → `192.168.56.10:30080`.
- Le Service NodePort envoie chaque visite vers un des 2 pods (un par worker, grâce à l'anti-affinité).

## Contenu du dépôt

```
ai-jobs-microk8s/
├── app/
│   ├── app.py                  # le site Flask : /, /api/stats, /health
│   ├── analytics.py            # les calculs pandas (KPI, regroupements)
│   ├── templates/index.html    # la page du dashboard
│   └── static/style.css
├── data/ai_jobs_market_2025_2026.csv   # le jeu de données (1500 lignes, 25 colonnes)
├── k8s/
│   ├── namespace.yaml          # namespace ai-jobs
│   ├── config.yaml             # ConfigMap + Secret d'exemple
│   ├── deployment.yaml         # 2 réplicas, nodeSelector, anti-affinité, probes, ressources
│   ├── service.yaml            # Service NodePort 30080
│   ├── ingress.yaml            # Ingress ai-jobs.local (Traefik)
│   ├── statefulset.yaml        # Redis de démo + PVC 512 Mi
│   ├── daemonset.yaml          # agent sur chaque worker
│   └── jobs.yaml               # Job csv-check + CronJob health-report
├── tests/                      # tests pytest de l'appli
├── tests-panne/observe.sh      # script d'observation pendant les tests de panne
├── scripts/
│   ├── k8s-node-projet.sh      # installation et jointure d'un nœud MicroK8s
│   └── kpi.py                  # vérification du CSV avec pandas
├── Dockerfile
└── requirements.txt
```

## L'application

Un petit site en Python avec **Flask** (les pages) et **pandas** (les calculs). Le CSV est lu une seule fois au démarrage.

| Route | Ce qu'elle renvoie |
| --- | --- |
| `/` | le dashboard : 7 KPI, filtres pays / catégorie, graphiques en barres, tableau des offres les mieux payées |
| `/api/stats` | les mêmes chiffres en JSON (`?country=...&category=...`) |
| `/health` | `{"status":"ok"}` : ce que Kubernetes surveille avec ses probes |

En haut de la page, le site affiche le **pod** et le **nœud** qui ont répondu. Pour le test T6, si le fichier `/tmp/ko` existe dans le conteneur, `/health` répond 503.

Lancer en local, sans Docker :

```bash
pip install -r requirements.txt
CSV_PATH=data/ai_jobs_market_2025_2026.csv python app/app.py     # http://localhost:8000
pytest -q                                                          # 6 tests
```

## Docker

```bash
docker build --build-arg APP_VERSION=1.1 -t ai-jobs-dashboard:1.1 .
docker run --rm -p 8000:8000 ai-jobs-dashboard:1.1
curl http://127.0.0.1:8000/health

# envoi dans le registre MicroK8s, pour que les workers puissent télécharger l'image
docker tag ai-jobs-dashboard:1.1 localhost:32000/ai-jobs-dashboard:1.1
docker push localhost:32000/ai-jobs-dashboard:1.1
```

## Déploiement sur le cluster

```bash
# extensions MicroK8s
microk8s enable dns metrics-server hostpath-storage ingress registry

# placement : seuls les workers portent le label
microk8s kubectl label node worker-a1 role=app-worker
microk8s kubectl label node worker-a2 role=app-worker

# l'appli
microk8s kubectl apply -f k8s/namespace.yaml
microk8s kubectl apply -f k8s/config.yaml
microk8s kubectl apply -f k8s/deployment.yaml
microk8s kubectl apply -f k8s/service.yaml
microk8s kubectl apply -f k8s/ingress.yaml

# StatefulSet, DaemonSet, Job et CronJob
microk8s kubectl apply -f k8s/statefulset.yaml
microk8s kubectl apply -f k8s/daemonset.yaml
microk8s kubectl apply -f k8s/jobs.yaml

microk8s kubectl get all -n ai-jobs -o wide
curl http://192.168.56.10:30080/health
```

## Tests de panne (résumé)

| Test | Action | Résultat observé |
| --- | --- | --- |
| T1 | rafraîchir 20 fois | 10 réponses de worker-a1, 10 de worker-a2 |
| T2 | supprimer un pod | recréé en 1 s par le ReplicaSet, l'autre pod répond pendant ce temps |
| T3 | éteindre worker-a1 | 0 échec sur 8 min 30 ; le pod remplaçant reste Pending (anti-affinité) |
| T4 | rallumer worker-a1 | retour à la normale en ~3 min 30 |
| T5 | éteindre worker-a2 | 1 seul échec sur 108 requêtes |
| T6 | readiness KO (`/tmp/ko`) | pod retiré du Service, puis redémarré par la liveness |
| T7 | éteindre le master | entrée par le master coupée ~5 min, l'appli répond toujours via les workers |

On a aussi testé la mise à jour 1.0 → 1.1, le rollback et la maintenance d'un nœud (cordon, drain, uncordon). Tous les détails et les captures sont dans notre rapport PDF.

## Incidents rencontrés

- **Réseau Host-only impossible** sur notre PC Windows → réseau NAT VirtualBox `k8s-net`.
- **VM lentes à cause d'Hyper-V**, le master plantait (« leaderelection lost ») → `--leader-elect=false` sur le scheduler et le controller-manager (un seul master).
- **CronJob en erreur sur le réseau de l'école** : le DNS de notre box (192.168.1.254) n'était plus joignable, Calico plantait en boucle (CrashLoopBackOff) et le DNS du cluster avec lui. Correction : DNS `8.8.8.8` dans netplan, et
  `microk8s kubectl set env ds/calico-node -n kube-system FELIX_HEALTHHOST=127.0.0.1`.

## Limites

Un seul master (pas de haute dispo du control plane), seulement 2 workers, une entrée NodePort sur une seule IP, et un stockage hostpath local à un nœud. Le détail et les pistes d'amélioration sont dans le rapport.

## Sécurité

Le kubeconfig, le token du Dashboard et le jeton de jointure du cluster **ne sont pas** dans ce dépôt. Le Secret de `k8s/config.yaml` est juste un exemple (`change-me`).
