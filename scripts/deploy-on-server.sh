#!/bin/bash
set -euo pipefail
# Executed by SSM as root on the K3s server. Inputs are public deployment artifacts.
tag="$1"
artifact="$2"
source /opt/conference/config.env
export AWS_DEFAULT_REGION
workdir=$(mktemp -d)
trap 'rm -rf "$workdir"' EXIT
aws s3 cp "$artifact" "$workdir/bundle.tar.gz" --only-show-errors
tar -xzf "$workdir/bundle.tar.gz" -C "$workdir"
k3s kubectl apply -f <(printf 'apiVersion: v1\nkind: Namespace\nmetadata:\n  name: conference\n')
/usr/local/sbin/project-registry-auth
umask 077
aws ssm get-parameter --name "$PARAM_PREFIX/db-rw" --with-decryption --query Parameter.Value --output text >"$workdir/DB_PASSWORD"
aws ssm get-parameter --name "$PARAM_PREFIX/app-key" --with-decryption --query Parameter.Value --output text >"$workdir/SECRET_KEY"
k3s kubectl -n conference create secret generic conference-secrets --from-file="$workdir/DB_PASSWORD" --from-file="$workdir/SECRET_KEY" --dry-run=client -o yaml | k3s kubectl apply -f -
previous=$(k3s kubectl -n conference get deployment conference-papers -o jsonpath='{.spec.template.spec.containers[0].image}' 2>/dev/null || true)
image="$REPOSITORY:$tag"
# Apply manifest, replacing public runtime settings only.
sed -e "s|__DB_HOST__|$DB_HOST|g" -e "s|__BUCKET__|$BUCKET|g" -e "s|__REGION__|$AWS_DEFAULT_REGION|g" -e "s|__IMAGE__|$image|g" -e "s|__TAG__|$tag|g" "$workdir/kubernetes/app.yaml" | k3s kubectl apply -f -
if ! k3s kubectl -n conference rollout status deployment/conference-papers --timeout=300s; then
  if [ -n "$previous" ]; then
    k3s kubectl -n conference rollout undo deployment/conference-papers
    k3s kubectl -n conference rollout status deployment/conference-papers --timeout=300s
  fi
  exit 1
fi
sed -e "s|__REGION__|$AWS_DEFAULT_REGION|g" -e "s|__PREFIX__|$PREFIX|g" "$workdir/kubernetes/logging.yaml" | k3s kubectl apply -f -
install -m 700 "$workdir/scripts/collect-metrics.py" /opt/conference/collect-metrics.py
echo 'PATH=/usr/local/bin:/usr/bin:/bin' >/etc/cron.d/project-app-metrics
echo '* * * * * root /usr/bin/python3 /opt/conference/collect-metrics.py' >>/etc/cron.d/project-app-metrics
k3s kubectl get nodes -L topology.kubernetes.io/zone
k3s kubectl -n conference get pods -o wide
k3s kubectl -n conference get hpa
