# Final Practice -- Notes

## Task 5: the monitoring signal

My alarm watches ReadyReplicas for the acs730-web Deployment, and in Task 2 it would have gone to ALARM a few minutes after the deploy, because the Pods never became Ready and the value stayed at 0 instead of 2.
I set the threshold to less than 2 for 3 one-minute periods because the Deployment wants 2 replicas with maxUnavailable 0, so a normal rollout never drops below 2, and 3 minutes gives a slow Pod time to start before the alarm fires.
