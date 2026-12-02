#!/usr/bin/env bash
# =====================================================================
#  TD MicroK8s / VirtualBox - configuration d'un noeud (master ou worker)
#  Ubuntu Server 24.04 - réseau VirtualBox "NAT Network" k8s-net
#  (192.168.56.0/24, passerelle 192.168.56.1) sur une seule carte enp0s3.
#
#  Usage (root) :
#    bash k8s-node.sh master master-a  192.168.56.10
#    bash k8s-node.sh worker worker-a1 192.168.56.11
#    bash k8s-node.sh worker worker-a2 192.168.56.12
#  Variables : REGEN_ID=1 (VM clonée), IFACE, MASTER_IP, CHANNEL
# =====================================================================
set -uo pipefail

ROLE="${1:?role: master|worker}"
NAME="${2:?hostname}"
IP="${3:?ip}"
IFACE="${IFACE:-enp0s3}"
GW="${GW:-192.168.56.1}"
MASTER_IP="${MASTER_IP:-192.168.56.10}"
CHANNEL="${CHANNEL:-1.35}"
REAL_USER="$(getent passwd 1000 | cut -d: -f1)"
USER_HOME="$(getent passwd 1000 | cut -d: -f6)"
ARGS=/var/snap/microk8s/current/args
JOIN_DIR=/tmp/k8s-join
JOIN_PORT=8088

log()  { printf '\n=== %s ===\n' "$*"; }
ok()   { printf '[OK] %s\n' "$*"; }
warn() { printf '[!!] %s\n' "$*"; }
set_arg() { sed -i "/^$2=/d" "$1"; echo "$2=$3" >> "$1"; }

[ "$(id -u)" -eq 0 ] || { echo "Lancer en root"; exit 1; }

# ---------------------------------------------------------------------
log "1. Identité unique (VM clonée : machine-id + clés SSH)"
if [ "${REGEN_ID:-0}" = "1" ]; then
  rm -f /etc/machine-id /var/lib/dbus/machine-id
  systemd-machine-id-setup >/dev/null
  ln -sf /etc/machine-id /var/lib/dbus/machine-id
  rm -f /etc/ssh/ssh_host_*; ssh-keygen -A >/dev/null
  ok "nouveau machine-id : $(cat /etc/machine-id)"
else
  ok "machine-id : $(cat /etc/machine-id)"
fi

# ---------------------------------------------------------------------
log "2. Hostname = $NAME (TD §4)"
hostnamectl set-hostname "$NAME"
if grep -q '^127\.0\.1\.1' /etc/hosts; then
  sed -i "s/^127\.0\.1\.1.*/127.0.1.1 $NAME/" /etc/hosts
else
  echo "127.0.1.1 $NAME" >> /etc/hosts
fi
sed -i '/# BEGIN k8s-lab/,/# END k8s-lab/d' /etc/hosts
cat >> /etc/hosts <<'EOF'
# BEGIN k8s-lab (projet fil rouge)
192.168.56.10 master-a
192.168.56.11 worker-a1
192.168.56.12 worker-a2
# END k8s-lab
EOF
ok "$(hostname)"

# ---------------------------------------------------------------------
log "3. IP fixe $IP/24 avec Netplan (TD §4.1)"
DNS="$(resolvectl dns "$IFACE" 2>/dev/null | sed 's/.*://' | xargs | tr ' ' ',')"
[ -n "$DNS" ] || DNS="$GW"
mkdir -p /root/netplan-backup
for f in /etc/netplan/*.yaml; do
  [ "$(basename "$f")" = "01-k8s.yaml" ] && continue
  [ -f "$f" ] && mv "$f" /root/netplan-backup/
done
echo 'network: {config: disabled}' > /etc/cloud/cloud.cfg.d/99-disable-network-config.cfg
cat > /etc/netplan/01-k8s.yaml <<EOF
network:
  version: 2
  ethernets:
    $IFACE:
      dhcp4: false
      addresses:
        - $IP/24
      routes:
        - to: default
          via: $GW
      nameservers:
        addresses: [$DNS]
EOF
chmod 600 /etc/netplan/01-k8s.yaml
cat /etc/netplan/01-k8s.yaml
netplan apply
sleep 3
ip -br address; ip route
ping -c 2 -W 2 "$GW" >/dev/null && ok "passerelle joignable" || warn "passerelle injoignable"
getent hosts archive.ubuntu.com >/dev/null && ok "DNS OK" || warn "DNS KO"

# ---------------------------------------------------------------------
log "4. MicroK8s $CHANNEL (TD §6)"
if ! snap list microk8s >/dev/null 2>&1; then
  snap install microk8s --classic --channel="$CHANNEL" || snap install microk8s --classic
fi
usermod -a -G microk8s "$REAL_USER"
install -d -m 0700 -o "$REAL_USER" -g "$REAL_USER" "$USER_HOME/.kube"
microk8s status --wait-ready >/dev/null
set_arg "$ARGS/kubelet" --node-ip "$IP"
if [ "$ROLE" = "master" ]; then
  set_arg "$ARGS/kube-apiserver" --advertise-address "$IP"
  # un seul master -> pas besoin d'election de leader (et ca faisait planter le master dans le TD)
  set_arg "$ARGS/kube-controller-manager" --leader-elect false
  set_arg "$ARGS/kube-scheduler" --leader-elect false
fi
snap restart microk8s >/dev/null
microk8s status --wait-ready >/dev/null
microk8s version
ok "kubelet --node-ip=$IP"
grep -q "alias kubectl='microk8s kubectl'" "$USER_HOME/.bash_aliases" 2>/dev/null || \
  echo "alias kubectl='microk8s kubectl'" >> "$USER_HOME/.bash_aliases"
chown "$REAL_USER:$REAL_USER" "$USER_HOME/.bash_aliases"

# ---------------------------------------------------------------------
if [ "$ROLE" = "master" ]; then
  log "5. Calico sur $IFACE"
  CNI="$ARGS/cni-network/cni.yaml"
  [ -f "$CNI" ] && sed -i 's/"first-found"/"interface='"$IFACE"'"/' "$CNI"
  for i in $(seq 1 30); do
    microk8s kubectl -n kube-system get ds calico-node >/dev/null 2>&1 && break; sleep 5
  done
  microk8s kubectl -n kube-system set env daemonset/calico-node IP_AUTODETECTION_METHOD="interface=$IFACE"
  microk8s kubectl -n kube-system rollout status ds/calico-node --timeout=300s

  log "6. Jeton de jointure (TD §7.1), servi 30 min sur http://$IP:$JOIN_PORT"
  mkdir -p "$JOIN_DIR"
  ALL="$(microk8s add-node --token-ttl 1800 --format short)"
  JOIN="$(echo "$ALL" | grep "$IP:25000" | head -n1)"
  [ -n "$JOIN" ] || JOIN="$(echo "$ALL" | grep 'microk8s join' | head -n1 | sed -E "s#join [^:]+:#join $IP:#")"
  echo "$JOIN --worker" > "$JOIN_DIR/join.sh"
  cat "$JOIN_DIR/join.sh"
  pkill -f "http.server $JOIN_PORT" 2>/dev/null || true
  nohup timeout 1800 python3 -m http.server "$JOIN_PORT" --bind "$IP" --directory "$JOIN_DIR" >/dev/null 2>&1 &
else
  log "5. Jointure comme worker (TD §7.2)"
  JOIN=""
  for i in $(seq 1 60); do
    JOIN="$(curl -fsS "http://$MASTER_IP:$JOIN_PORT/join.sh" 2>/dev/null)" && [ -n "$JOIN" ] && break
    echo "attente du master ($i)..."; sleep 10
  done
  [ -n "$JOIN" ] || { warn "pas de commande de jointure"; exit 1; }
  echo "$JOIN"
  ok_join=0
  for t in 1 2 3 4 5 6; do
    if eval "$JOIN"; then ok_join=1; break; fi
    warn "jointure échouée (essai $t), nouvel essai dans 30 s"; sleep 30
  done
  [ "$ok_join" = 1 ] || { warn "jointure impossible"; exit 1; }
  set_arg "$ARGS/kubelet" --node-ip "$IP"
  snap restart microk8s.daemon-kubelite >/dev/null 2>&1 || snap restart microk8s >/dev/null
  ok "worker joint au master $MASTER_IP"
fi
log "Terminé : $NAME ($IP)"
