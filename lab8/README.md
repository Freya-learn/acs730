# Lab 8 - Security and Policy-as-Code

## 1. The required check

tfsec runs on every pull request that changes lab8/. The job is in
.github/workflows/lab8-policy.yml and runs
tfsec lab8 --minimum-severity HIGH --no-color. The scan step has no
|| true, no continue-on-error and no soft_fail, so any HIGH or CRITICAL
finding makes tfsec exit 1 and the job fails. I first merged a clean
baseline (PR "Lab 8 baseline"), so GitHub had seen the check once.
Then I went to Settings -> Branches and edited the existing classic
branch protection rule for main: Require a pull request before merging
(no approvals), and Require status checks to pass before merging with
tfsec as the only required check. I removed the old Lab 5 checks from
this rule, because they never run on lab8 pull requests and would block
every merge. The rule is still enabled.
Evidence: evidence/required-status-checks.json, evidence/branch-protection.png.

## 2. The misconfiguration, the block and the fix

On the lab8-submission branch I made two bad changes in main.tf.
First, SSH ingress open to 0.0.0.0/0: aws-ec2-no-public-ingress-sgr,
CRITICAL. With 0.0.0.0/0 anyone on the internet can reach port 22 and
try passwords, keys or SSH bugs, but with a /32 only one address can
even connect. Second, the EBS volume with encrypted = false and no
kms_key_id: aws-ec2-enable-volume-encryption, HIGH. If a snapshot of
this volume is shared or a disk is recovered, anyone who gets it can
read the data, and there is no key I can revoke. tfsec exited 1
(evidence/tfsec-before.txt), the tfsec check failed on the pull request,
and GitHub blocked the merge: mergeStateStatus was BLOCKED
(evidence/pr-mergeable-blocked.json, evidence/pr-checks-blocked.txt,
evidence/pr-blocked.png). So the merge was prevented, not only flagged.
Then on the same pull request I changed cidr_blocks back to
[var.admin_cidr], and the volume back to encrypted = true with
kms_key_id = aws_kms_key.artifacts.arn. tfsec said "No problems
detected!" with exit 0 (evidence/tfsec-after.txt), and mergeStateStatus
became CLEAN (evidence/pr-mergeable-passing.json,
evidence/pr-checks-passing.txt, evidence/pr-passing.png).

## 3. The policy, the ignore and the scan

policies/lab8-deploy-policy.json replaces PowerUserAccess. Three things
PowerUserAccess allows that my policy does not: launching resources in
any region (my policy allows EC2 changes only in us-east-1), reading and
deleting any S3 bucket in the account (my policy allows only buckets
named acs730-lab8-*), and using any other service such as RDS, EKS or
SageMaker. My policy also denies IAM identity changes (iam:CreatePolicy,
iam:CreateUser, iam:CreateAccessKey and others) and denies stopping or
deleting CloudTrail. iam:PassRole is allowed only for LabRole and only
to EC2, because RunInstances with an instance profile needs it.
The handout expected aws iam create-policy to return AccessDenied, but
in my account it succeeded as assumed-role/LabRole. I deleted the policy
right away and checked with get-policy, which returned NoSuchEntity
(evidence/iam-create-policy-accessdenied.txt). So in this account
LabRole is allowed to create IAM policies.
There is exactly one ignore in main.tf (evidence/tfsec-ignores.txt):
tfsec:ignore:aws-s3-enable-versioning on the artifacts bucket, signed
by Liyang Yin on 2026-12-11. This is a MEDIUM finding. The risk is
acceptable because the bucket only holds tfsec and gitleaks reports that
one command can make again, so versioning would only pay for copies.
I would remove the ignore if the bucket ever stored anything that cannot
be rebuilt.
For secrets I ran gitleaks detect --source . --redact over the whole git
history, not only the working tree. It scanned 64 commits, found no
leaks, and exited 0 (evidence/gitleaks-history.txt,
evidence/gitleaks-report.json).

## 4. LabRole vs voclabs

The Learner Lab has two different identities, and neither one has all
the permissions of the other. My workstation calls AWS as its instance
profile, LabRole (assumed-role/LabRole). The Vocareum console, and any
CLI set up with the keys from the AWS Details panel, act as voclabs.
A GitHub runner has no AWS identity at all, until refresh-gha-creds.sh
pushes a session into the repository secrets, and that session is
voclabs, not LabRole. So the same command can work on the workstation
(LabRole) and fail in CI (voclabs), or the other way round, because each
role has its own policy. My own Part 8 result shows why this must be
tested, not assumed: iam:CreatePolicy was expected to be denied, but it
was allowed for assumed-role/LabRole in my account. The lab8-policy
workflow avoids this problem, because tfsec only reads files and uses
no AWS credentials.
