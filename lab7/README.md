# Lab 7 - Kubernetes on kind

## Week 9

### 1. Tool versions

- kubectl v1.31.1
- kind v0.24.0
- kubeconform v0.8.0

I pinned the versions so the result is the same every time.
If kubectl is a different version from the kind node, I can get
version skew warnings, and some API calls may not exist.
Also my local kubeconform and the CI kubeconform are the same version,
so they check the files the same way.

### 2. Why kind on EC2 and not EKS

This is a cost decision. The Learner Lab gives $50 for the whole term.
An EKS control plane costs about $0.10 per hour, about $73 per month,
even when nothing is running on it. That is more than the whole budget.
kind runs the cluster as Docker containers on my workstation,
which I already pay for, so the cluster itself costs nothing extra.
eks:CreateCluster is allowed in this account. So I did not use EKS
because of cost, not because of permissions.

### 3. What a label selector does

The Deployment uses selector.matchLabels (app: acs730-lab4) to find
its own pods. The Service has its own selector. It decides which pod
IPs go into its Endpoints. The Service does not copy the selector
from the Deployment, they are separate.
If the Deployment selector does not match the pod labels, it keeps
creating pods but does not see them as its own.
If the Service selector does not match, the pods are healthy but
kubectl get endpoints shows <none> and curl hangs.

### Other notes

- Rebuild from nothing: lab7/scripts/create-cluster.sh deletes the old
  cluster, creates a new one from kind-cluster.yaml, builds the Lab 4
  image and loads it with kind load. Then it applies namespace.yaml first,
  and then the whole k8s/ folder. kubectl reads a folder in filename
  order, so configmap.yaml would go before namespace.yaml and fail
  with namespace "lab7" not found.
- Tag v1, not latest: latest does not say which version is running,
  and there is nothing to roll back to.
- Why kind load: the kind node is a separate container with its own
  image store. Before I ran kind load, the pods were in ErrImagePull
  and ImagePullBackOff, because they tried to pull acs730-lab4:v1
  from Docker Hub.
- NodePort: kind has no cloud provider. With type LoadBalancer,
  EXTERNAL-IP stays <pending> forever with no error. NodePort 30080
  is mapped to the workstation in kind-cluster.yaml.
- Scaling: week09-scaling.txt shows 2/2 before and 4/4 after.
  Two pods were new (3s) and the two old pods kept running.
  When I deleted all pods, the ReplicaSet created new ones
  right away, because the desired state was still 4.
- Note: the workstation root disk was 8 GB and became 100% full after
  kind create cluster. I resized the EBS volume to 20 GB
  (growpart + xfs_growfs).

## Week 10

### 4. Why a GitHub-hosted runner cannot reach the cluster

This is a network reachability problem, not a permissions problem.
The kind API server listens on 127.0.0.1 inside a Docker container
on my EC2 workstation. It has no public address, no DNS name, and
there is a security group in front of the workstation. A GitHub-hosted
runner is a VM in GitHub's network, and there is no inbound path from
there to my cluster. No token or secret can fix this, because there is
nothing to connect to.
A self-hosted runner works because it runs on the workstation itself.
It connects outbound to GitHub to get jobs, and runs them next to
Docker and the cluster.
lab7-ci.yml is fine on ubuntu-latest because it only checks files
with kubeconform. It never needs the cluster.

### 5. Security risk of a self-hosted runner on a public repository

Risk: the runner runs the workflow from the commit that triggered it,
on my workstation, as ec2-user, with the LabRole instance profile and
my kubeconfig. The repository is public. If the deploy workflow ran on
pull_request, anyone could fork the repo, open a pull request, and run
their own code on my workstation.

Mitigations I applied:
- lab7-deploy.yml runs only on push to main (and workflow_dispatch).
  There is no pull_request trigger. Only I can push to main.
- Settings -> Actions -> General: "Require approval for all external
  contributors" for fork pull request workflows. This is a second layer.
- The pipeline uses the lab7-deployer ServiceAccount, not cluster-admin.
  It cannot delete, cannot read Secrets, and only works in lab7.
- The runner token is not in the repository. The runner is in
  ~/actions-runner, outside the repo.
- I removed the runner at the end of the lab.

Residual risk: anyone who can push to main (me, or someone who steals
my GitHub credentials) can still run any code on the workstation as
ec2-user. ec2-user is in the docker group, which is almost the same as
root on this machine, and it has the LabRole credentials. The
mitigations reduce who can trigger a job, but they do not reduce what
a job can do. To reduce this risk more, I would use an ephemeral
runner, or a runner on a separate throwaway machine, not on my
workstation.

### What the ServiceAccount can and cannot do

From week10-auth-can-i.txt:
- patch deployments in lab7: yes
- delete deployments in lab7: no
- get secrets in lab7: no
- create namespaces: no
- delete nodes: no

It can write ConfigMaps because a deploy can change configuration.
It cannot read Secrets, because reading Secrets means reading every
credential in the namespace. The pods still get APP_TOKEN, because
the kubelet on the node reads the Secret with its own identity,
not the identity that created the Deployment.

Note: the script stopped after the first "no", because
kubectl auth can-i returns exit code 1 for "no" and the script uses
set -e. I added || true to the five can-i lines so all five answers print.

### Why rollout status is its own step

kubectl set image returns success as soon as the API server accepts
the change. It does not check if any pod started. kubectl rollout status
waits until the new pods are ready, and exits with an error after
the 120s timeout. Because it is its own step, the error fails the job.
Without it, the broken deploy would show green.

In my test I changed the readinessProbe path to /not-a-real-path.
The new pod was Running but stayed 0/1. The old two pods stayed 1/1
and kept serving. After 120 seconds the job failed at
"Wait for the rollout" with "timed out waiting for the condition"
(week10-deploy-red.txt, week10-deploy-red.png). curl /healthz still
returned status ok, so the pipeline failed but the service did not.

### Rollback

I used the lab7-deployer kubeconfig for the rollback.
The first kubectl rollout undo did not fix it. The broken deploy
made two revisions: "Apply the manifests" (image v1 with the bad probe)
and "Point the Deployment at this build" (new image with the bad probe).
undo only goes back one revision, so it went to the other bad one.
I checked kubectl rollout history --revision=2, saw it had the image
sha-a4527442dbde and /healthz, and ran
kubectl rollout undo --to-revision=2. Then the rollout finished and
the probe path was /healthz again (week10-rollout-undo.txt).

rollout undo only changed the cluster, not the repository. main still
had /not-a-real-path, so the next deploy would break it again.
So I also merged a fix to main (PR "Fix probe"), and that deploy was green.

Note: main has branch protection that requires the Lab 5 checks.
Those checks only run when lab5/ changes, so they never run on a lab7
pull request. I merged the lab7 pull requests with gh pr merge --admin.

## Experiments

### Experiment A: change a ConfigMap and watch nothing happen

Prediction: after I apply a new ConfigMap, the running pods will not
see the new value.

What I did: I changed LOG_LEVEL from info to debug in configmap.yaml
and applied it. kubectl exec deploy/acs730-lab4 -- printenv LOG_LEVEL
still showed info. After kubectl rollout restart, it showed debug.

Explanation: envFrom values are put into the container only when the
container starts. Running pods keep the old environment. So a deploy
that only changes a ConfigMap can report success but change nothing.
I set it back to info and restarted again.

### Experiment B: test the trigger, not the permissions

Prediction: when I open a pull request that changes lab7/, only
lab7-ci runs, on a GitHub-hosted runner. lab7-deploy does not run.

What I saw: on the final pull request, gh pr checks showed only
lab7-ci/validate (pull_request). gh run list showed no new
lab7-deploy run for the pull request. lab7-deploy ran only after
the merge, on push to main, on my self-hosted runner.

Explanation: lab7-ci is safe on pull_request because it runs on a
throwaway GitHub VM and only reads files. lab7-deploy runs on my
workstation, so if it ran on pull_request, anyone who opens a PR
could run code there. The trigger (push to main only) is the main
control. "Require approval for all external contributors" is a second
layer, because if I approve a run by mistake, the code still runs.
