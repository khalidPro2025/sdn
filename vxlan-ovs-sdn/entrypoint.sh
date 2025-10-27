#!/usr/bin/env bash
set -euo pipefail

log(){ printf '%s %s\n' "[$(date -Is)]" "$*"; }

# ---- Paramètres (overridables par variables d'env) ----
BRIDGE_NAME="${BRIDGE_NAME:-br-vx}"
VXLAN_KEY="${VXLAN_KEY:-100}"
WAN_IF="${WAN_IF:-enp0s3}"
LOCAL_IP="${LOCAL_IP:-192.168.1.19}"
PEERS="${PEERS:-192.168.1.9}"
MTU="${MTU:-1450}"
OF_VERSION="${OF_VERSION:-OpenFlow13}"
ODL_ADDR="${ODL_ADDR:-192.168.1.19:6653}"
OF_SSL="${OF_SSL:-false}"

log "OVS container starting:
  BRIDGE_NAME=$BRIDGE_NAME
  VXLAN_KEY=$VXLAN_KEY
  WAN_IF=$WAN_IF
  LOCAL_IP=$LOCAL_IP
  PEERS=$PEERS
  MTU=$MTU
  OF_VERSION=$OF_VERSION
  ODL_ADDR=$ODL_ADDR
  OF_SSL=$OF_SSL
"

# 0) Charger le module noyau OVS (si pas déjà présent)
modprobe openvswitch 2>/dev/null || true

# 1) Détection auto de l’IP locale si demandé
if [ "$LOCAL_IP" = "auto" ]; then
  LOCAL_IP=$(ip -4 addr show "$WAN_IF" | awk '/inet /{print $2}' | cut -d/ -f1 | head -n1 || true)
fi
[ -n "$LOCAL_IP" ] || { log "ERROR: LOCAL_IP introuvable"; exit 1; }

# 2) Démarrage d’OVS si non présent
if ! pgrep -x ovsdb-server >/dev/null 2>&1; then
  /usr/share/openvswitch/scripts/ovs-ctl start --system-id=random || true
fi
for i in {1..40}; do [ -S /var/run/openvswitch/db.sock ] && break; sleep 0.5; done
[ -S /var/run/openvswitch/db.sock ] || { log "ERROR: OVS DB socket indisponible"; exit 1; }

# 3) Création du bridge
ovs-vsctl --may-exist add-br "$BRIDGE_NAME"
ovs-vsctl set bridge "$BRIDGE_NAME" protocols="$OF_VERSION" fail-mode=secure || true
ip link set "$BRIDGE_NAME" up || true
ip link set "$BRIDGE_NAME" mtu "$MTU" || true

# 4) Ajout des ports VXLAN vers les peers
idx=0
IFS=',' read -ra P <<< "$PEERS"
for peer in "${P[@]}"; do
  peer="$(echo "$peer" | xargs)"; [ -z "$peer" ] && continue
  name="vxlan-$idx"
  ovs-vsctl --may-exist add-port "$BRIDGE_NAME" "$name" \
    -- set interface "$name" type=vxlan \
       options:remote_ip="$peer" \
       options:local_ip="$LOCAL_IP" \
       options:key="$VXLAN_KEY" \
       options:dst_port="4789" mtu_request="$MTU"
  idx=$((idx+1))
done

# 5) Déclaration du contrôleur ODL
CTRL="tcp:$ODL_ADDR"
[ "$OF_SSL" = "true" ] && CTRL="ssl:$ODL_ADDR"
ovs-vsctl set-controller "$BRIDGE_NAME" "$CTRL" || true

# Sécuriser le manager : écoute seulement en local
ovs-vsctl set-manager ptcp:6640:127.0.0.1 || true

# 6) Diagnostics OVS
ovs-vsctl show
ovs-ofctl -O "$OF_VERSION" show "$BRIDGE_NAME" 2>/dev/null || true

# 7) Suivi des logs (plus robuste, prend tous les logs OVS)
/bin/sh -c "tail -F /var/log/openvswitch/*.log"
