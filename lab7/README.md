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

## Experiments

(to be added)

## Week 10

(to be added in Part 2 of 2)
