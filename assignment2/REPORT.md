# Assignment 2 - Ansible Role, Pipeline Converge and a Packer Golden AMI

## Introduction

In this assignment I reached one end state in two ways. The end state is a small web server: a systemd service that runs the Python web server as an unprivileged user and serves a page on port 80.

- **Way 1, configure after boot:** Terraform creates stock Amazon Linux 2023 instances, and an Ansible role configures them right after `terraform apply` in GitHub Actions.
- **Way 2, bake before boot:** Packer runs the same Ansible role once and saves the result as a golden AMI. An instance launched from it needs no configuration step.

Then I measured both ways with the same clock and compared them with my own numbers.

## Folder layout

| Path | What it holds |
|---|---|
| `terraform/main.tf` | Security group (port 80 only, no port 22) and two instances with the tags the inventory uses. State is in the Week 3 S3 bucket, key `assignment2/terraform.tfstate`. |
| `ansible/ansible.cfg` | Points at `inventory/` and enables the `amazon.aws.aws_ec2` plugin. |
| `ansible/inventory/assignment2.aws_ec2.yml` | Dynamic inventory. |
| `ansible/inventory/group_vars/role_web.yml` | SSM connection settings for the `role_web` group. |
| `ansible/site.yml` | A thin play that only calls the role. |
| `ansible/roles/webserver/` | The role, created with `ansible-galaxy init`. |
| `packer/web.pkr.hcl` | Golden AMI build that runs the same `site.yml` and role. |
| `scripts/boot-to-ready.sh` | Polls the instance until HTTP 200 and prints the seconds since launch. |
| `../.github/workflows/assignment2.yml` | Pipeline: `terraform apply`, then the Ansible converge. |

## Task 1 - Dynamic inventory

The inventory uses the `amazon.aws.aws_ec2` plugin. It asks EC2 at run time for instances with the tag `Assignment=assignment2` that are `running`. The tag is set in Terraform, so the tag is the contract between Terraform and Ansible. The `Role` tag becomes the group `role_web` with `keyed_groups`.

Hosts are named by their `Name` tag. The instance id is filled in at run time with `compose` and passed to Session Manager. Because of this, no host list, IP address or instance id is stored in the repository.

Evidence: `evidence/inventory-graph.txt` shows both instances under `@aws_ec2` and `@role_web`.

## Task 2 - Role structure

The role was created with `ansible-galaxy init webserver` and keeps that layout (`evidence/role-tree.txt`).

- `defaults/main.yml` - user, directory, port, page title and build tag.
- `tasks/main.yml` - install python3, create the service user, create the directory, render the page, install the unit, enable and start the service. All modules use fully-qualified names (for example `ansible.builtin.template`).
- `handlers/main.yml` - restarts the service only when the unit file changes.
- `templates/index.html.j2` and `templates/acs730-web.service.j2` - both render values from `defaults`. The `build_tag` value is `ansible-converge` by default and Packer overrides it to `golden-ami`, so the page shows which way built the server.

`evidence/template-rendered.txt` is the page read back from both hosts after a converge.

## Task 3 - Idempotency

I ran the same playbook twice, back to back, with nothing edited between the runs.

| Run | Result on each host |
|---|---|
| Run 1 (`evidence/idempotency-run1.txt`) | ok=8, changed=6, failed=0 |
| Run 2 (`evidence/idempotency-run2.txt`) | ok=7, changed=0, failed=0 |

The role is idempotent because every task describes a state, not an action: `state: present` instead of `latest`, no `shell` or `command` tasks, and the restart goes through a handler, so it only runs when the unit file really changed.

## Task 4 - Pipeline integration and connection method

The workflow `.github/workflows/assignment2.yml` is at the repository root and is scoped with `paths: assignment2/**`. In one job it runs `terraform init`, `plan`, `apply`, and then immediately the step "Converge the instances with Ansible over SSM". There is no manual step between them. Evidence: `evidence/pipeline-run.png` (apply 20 s, converge 1 min 5 s, whole job 2 min 19 s).

**Connection method: Option A, Ansible over SSM** (`community.aws.aws_ssm`).

Why I chose it:
- No inbound SSH at all. The security group only opens port 80. The SSM agent on the instance makes an outbound connection, so the runner does not need to reach the instance on the network.
- No SSH key exists, so there is no private key to store in GitHub secrets, to rotate, or to leak.
- It uses the same session-scoped Academy credentials the workflow already uses for Terraform. They expire with the lab session, which limits the damage if they ever leak.
- File transfer uses the Week 3 state bucket, so no new bucket was needed.
- Option B would need extra steps to create, import and always delete a key pair, plus port 22 open to the runner, so it has more parts that can fail.

The workflow runs only on the `assignment2` branch, so merging to `main` after cleanup does not create the infrastructure again.

## Task 5 - Golden AMI

`packer/web.pkr.hcl` starts from the latest Amazon Linux 2023 image and runs the same `ansible/site.yml` and `webserver` role, with `build_tag=golden-ami`. One definition is used for both ways, so the two results cannot drift apart. The temporary build security group allows SSH only from the public address of the machine that runs Packer, not from `0.0.0.0/0`.

- `packer validate` passed.
- The build finished in **4 minutes 6 seconds** and created AMI `ami-01399755a04e8c4a0` (`evidence/packer-build.txt`, `evidence/ami-describe.json`, `evidence/golden-ami.png`).
- In the build log and in `ami-describe.json`, the addresses and the id of the temporary build instance are redacted. The AMI id is kept.

## Task 6 - Boot-to-ready comparison

Both numbers use the same two clock positions:
- **Start:** the moment `aws ec2 run-instances` returned.
- **Stop:** the first `curl` to the instance on port 80 that returned HTTP 200.

Both instances used t3.micro, the same security group and the same instance profile.

| Way | Seconds | Evidence |
|---|---|---|
| Stock AL2023 + Ansible role over SSM | **74** | `evidence/boot-to-ready-ansible.txt` |
| Golden AMI from Packer | **19** | `evidence/boot-to-ready-golden.txt` |

The golden AMI was about 55 seconds (about 4 times) faster. The time did not disappear, it moved. The golden instance only has to boot and start a service that is already installed. The Ansible instance also has to wait for the SSM agent to register, gather facts, install packages and render files, and this happens again on every new instance. The Packer build paid 4 minutes 6 seconds once instead. With my numbers, 246 / 55 is about 4.5, so after about 5 launches the build time is paid back.

## Task 7 - Comparison: many deploys a day vs one deploy a month

**Team that deploys dozens of times a day: I recommend the golden AMI, with Ansible as the tool that builds it.**
- Every scale-out and every replacement is fast: 19 s instead of 74 s on each new instance. In an autoscaling group this decides how quickly new capacity can take traffic.
- Every instance starts from the same tested image, so there is no difference between servers and no surprise when the upstream package changes on the day of a launch. The package changes only when a new image is built and tested.
- The 4-minute build is paid once per change, not once per instance. Builds should run in the pipeline for each change, and old AMIs and snapshots must be cleaned up, because they keep costing money.
- The cost: even a small change needs a new image and a rolling replacement of instances, and a patch reaches the fleet only after a build plus a rollout.

**Team that deploys once a month: I recommend Terraform plus the Ansible converge.**
- With few deploys and a handful of long-lived servers, 55 seconds per launch does not matter.
- There is no image pipeline to maintain, no AMIs and snapshots to track and pay for, and a change is just an edit to the role and a pipeline run.
- A security patch can reach running servers in minutes by running the role again, without replacing them.
- The cost: each new instance installs packages at boot, so if the upstream repository changes or is down, a new server can come up different from the old ones or fail to configure. Running the role on a schedule also helps catch drift.

## Conclusion

I built one Ansible role and used it twice: after boot through the pipeline, and before boot through Packer. The role was idempotent (changed=0 on the second run), the pipeline ran the converge right after `terraform apply` over SSM with no SSH and no stored key, and the golden AMI was ready in 19 seconds compared with 74 seconds. For my own work I would adopt the golden AMI built from the same role: the build cost is paid once, every launch is fast and identical, and keeping the role as the single definition means I can still run it directly on long-lived servers when I need a quick patch. Finally, I deleted the instances, deregistered the AMI and deleted its snapshot, and `cleanup-check.sh` showed only my workstation running.
