#!/usr/bin/env bash
cd "$(dirname "$0")/.."
want=$(grep 'tag:' helm/petclinic/values.yaml | cut -d'"' -f2)
kubectl annotate application petclinic -n argocd argocd.argoproj.io/refresh=hard --overwrite

echo "Waiting for Argo CD to apply $want"
for i in $(seq 30); do
  kubectl get deployment petclinic -o jsonpath='{..image}' | grep -q ":$want" && break
  [ "$i" = 30 ] && { echo "Argo CD did not sync, nothing reverted"; exit 1; }
  sleep 10
done

check() {
  kubectl rollout status deployment/petclinic --timeout=420s || return 1
  kubectl port-forward service/petclinic 8099:80 >/dev/null &
  pf=$!
  sleep 5
  curl -fsS localhost:8099/actuator/health && curl -fsS -o /dev/null "localhost:8099/owners?lastName="
  result=$?
  kill $pf
  return $result
}

if check; then
  echo "SMOKE TEST PASSED"
else
  echo "SMOKE TEST FAILED, rolling back"
  git revert HEAD --no-edit && git push
fi
