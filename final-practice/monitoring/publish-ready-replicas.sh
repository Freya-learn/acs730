#!/usr/bin/env bash
# Run every minute from cron: * * * * * /home/ec2-user/acs730/final-practice/monitoring/publish-ready-replicas.sh
export KUBECONFIG=/home/ec2-user/.kube/config
ready=$(kubectl -n acs730-final get deployment acs730-web -o jsonpath='{.status.readyReplicas}')
if [ -z "$ready" ]; then
  ready=0
fi
aws cloudwatch put-metric-data --region us-east-1 --namespace ACS730/Final \
  --metric-name ReadyReplicas --dimensions Deployment=acs730-web --value "$ready" --unit Count
