#!/bin/bash
# observe.sh DUREE_SECONDES [PAS]
# Toutes les PAS secondes : heure | reponse de http://192.168.56.10:30080/health | noeuds | pods | endpoints
D=${1:-120}; P=${2:-5}
k() { microk8s kubectl "$@" 2>/dev/null; }
fin=$(( $(date +%s) + D ))
while [ "$(date +%s)" -lt "$fin" ]; do
  h=$(curl -s --max-time 2 http://192.168.56.10:30080/health | sed -E 's/.*"node":"([^"]+)".*"status":"([^"]+)".*/\2 par \1/')
  [ -n "$h" ] || h="ECHEC"
  n=$(k get nodes --no-headers | awk '{printf "%s=%s ", $1, $2}')
  p=$(k get pods -n ai-jobs -l app=ai-jobs --no-headers -o custom-columns=N:.metadata.name,NODE:.spec.nodeName,PH:.status.phase,RDY:.status.containerStatuses[0].ready,DEL:.metadata.deletionTimestamp | awk '{t=($5=="<none>")?"":"/Terminating"; printf "%s@%s:%s%s(ready=%s) ", substr($1,length($1)-4), $2, $3, t, $4}')
  e=$(k get endpointslice -n ai-jobs -l kubernetes.io/service-name=ai-jobs -o jsonpath='{range .items[*].endpoints[*]}{.addresses[0]}={.conditions.ready} {end}')
  printf '%s | health: %-22s | %s| %s| endpoints: %s\n' "$(date +%T)" "$h" "$n" "$p" "$e"
  sleep "$P"
done
