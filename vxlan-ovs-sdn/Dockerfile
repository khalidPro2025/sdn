FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && \
    apt-get install -y --no-install-recommends \
      openvswitch-switch openvswitch-common iproute2 iputils-ping jq ca-certificates util-linux \
    && rm -rf /var/lib/apt/lists/*

# Script de démarrage
COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

# Defaults côté SDN (OVS-A)
ENV BRIDGE_NAME=br-vx \
    VXLAN_KEY=100 \
    WAN_IF=enp0s3 \
    LOCAL_IP=192.168.1.19 \
    PEERS=192.168.1.9 \
    MTU=1450 \
    OF_VERSION=OpenFlow13 \
    ODL_ADDR=192.168.1.19:6653 \
    OF_SSL=false

ENTRYPOINT ["/entrypoint.sh"]
