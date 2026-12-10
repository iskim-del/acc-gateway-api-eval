#!/bin/bash
# Phase 1: Envoy Gateway 설치 (재현용). 버전 고정: EG v1.10.0 / Gateway API v1.6.1 standard
set -euo pipefail
cd "$(dirname "$0")"
EXPECTED_CTX=kubernetes-admin@kubernetes
EG_VERSION=v1.10.0
[ "$(kubectl config current-context)" = "$EXPECTED_CTX" ] || { echo "context 불일치, 중단"; exit 1; }

# 1) CRD (Gateway API standard + EG). 파일 재생성 시:
#    helm template eg-crds oci://docker.io/envoyproxy/gateway-crds-helm --version $EG_VERSION \
#      --set crds.gatewayAPI.enabled=true --set crds.gatewayAPI.channel=standard \
#      --set crds.envoyGateway.enabled=true > crds-$EG_VERSION.yaml
kubectl apply --server-side -f crds-$EG_VERSION.yaml

# 2) 컨트롤러
helm upgrade --install eg oci://docker.io/envoyproxy/gateway-helm --version $EG_VERSION \
  -n envoy-gateway-system --skip-crds -f eg-values.yaml --wait --timeout 5m

# 3) EnvoyProxy + GatewayClass, Gateway
kubectl apply -f envoyproxy.yaml
kubectl apply -f gateway.yaml
kubectl wait -n gw-test gateway/eg --for=condition=Programmed --timeout=180s
