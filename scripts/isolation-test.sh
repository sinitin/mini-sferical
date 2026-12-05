#!/usr/bin/env bash
# Proves tenant isolation on Mini Sferical. Every check should print PASS.
# Prerequisite: kubectl contexts named "pharma" and "bank" (see the README, step 6).
set -uo pipefail

pass() { echo "  PASS  $1"; }
fail() { echo "  FAIL  $1"; FAILED=1; }
FAILED=0

echo "1. RBAC: a Pharma developer cannot see Bank's namespace"
if kubectl --context pharma -n bank get pods >/dev/null 2>&1; then
  fail "pharma could list pods in bank"
else
  pass "pharma is forbidden in bank"
fi

echo "2. RBAC: a Pharma developer can work in their own namespace"
if kubectl --context pharma -n pharma get pods >/dev/null 2>&1; then
  pass "pharma can list its own pods"
else
  fail "pharma cannot list its own pods"
fi

echo "3. Network: a Bank pod cannot reach Pharma's service"
kubectl --context bank -n bank run nettest --image=public.ecr.aws/docker/library/busybox:stable \
  --restart=Never --command -- sleep 120 >/dev/null 2>&1
kubectl --context bank -n bank wait --for=condition=Ready pod/nettest --timeout=90s >/dev/null 2>&1
if kubectl --context bank -n bank exec nettest -- wget -q -T 5 -O /dev/null http://hello.pharma.svc.cluster.local >/dev/null 2>&1; then
  fail "bank reached pharma's service"
else
  pass "bank cannot reach pharma (timed out or refused)"
fi

echo "4. Network: the same pod CAN reach Bank's own service"
if kubectl --context bank -n bank exec nettest -- wget -q -T 5 -O /dev/null http://hello.bank.svc.cluster.local >/dev/null 2>&1; then
  pass "bank reaches its own service"
else
  fail "bank cannot reach its own service (check NetworkPolicy enforcement in the VPC CNI)"
fi
kubectl --context bank -n bank delete pod nettest --now >/dev/null 2>&1

echo "5. Policy: a privileged container is rejected"
if kubectl --context pharma -n pharma run priv --image=public.ecr.aws/docker/library/busybox:stable \
     --restart=Never --overrides='{"spec":{"containers":[{"name":"priv","image":"public.ecr.aws/docker/library/busybox:stable","command":["sleep","60"],"securityContext":{"privileged":true}}]}}' \
     >/dev/null 2>&1; then
  fail "privileged pod was admitted"
  kubectl --context pharma -n pharma delete pod priv --now >/dev/null 2>&1
else
  pass "privileged pod rejected"
fi

echo "6. Policy: an image from an unapproved registry is rejected"
if kubectl --context pharma -n pharma run badimage --image=docker.io/library/busybox:stable \
     --restart=Never --command -- sleep 60 >/dev/null 2>&1; then
  fail "image from docker.io was admitted"
  kubectl --context pharma -n pharma delete pod badimage --now >/dev/null 2>&1
else
  pass "unapproved registry rejected"
fi

echo "7. Quota: Bank cannot exceed its CPU quota"
if kubectl --context bank -n bank run greedy --image=public.ecr.aws/docker/library/busybox:stable \
     --restart=Never --overrides='{"spec":{"containers":[{"name":"greedy","image":"public.ecr.aws/docker/library/busybox:stable","command":["sleep","60"],"resources":{"requests":{"cpu":"8"},"limits":{"cpu":"8"}}}]}}' \
     >/dev/null 2>&1; then
  fail "bank exceeded its quota"
  kubectl --context bank -n bank delete pod greedy --now >/dev/null 2>&1
else
  pass "quota enforced"
fi

echo
if [ "$FAILED" -eq 0 ]; then echo "All isolation checks passed."; else echo "Some checks failed - see above."; exit 1; fi
