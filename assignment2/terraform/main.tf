terraform {
  required_version = ">= 1.10.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.60"
    }
  }

  # Same state bucket as Assignment 1, its own key. The workstation and
  # the pipeline share this state, so either one can destroy.
  backend "s3" {
    bucket       = "acs730-tfstate-731254789382"
    key          = "assignment2/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}

provider "aws" {
  region = var.aws_region
}

variable "aws_region" {
  type    = string
  default = "us-east-1"
}

variable "instance_count" {
  description = "How many web servers. Two proves the inventory is dynamic."
  type        = number
  default     = 2
}

data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

resource "aws_security_group" "web" {
  name        = "acs730-a2-sg"
  description = "ACS730 Assignment 2 web servers - port 80 in, nothing else"

  # No port 22 rule. Ansible arrives over SSM, which is an outbound
  # connection from the instance.

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "acs730-a2-sg", Project = "acs730", Assignment = "assignment2" }
}

resource "aws_instance" "web" {
  count                  = var.instance_count
  ami                    = data.aws_ssm_parameter.al2023.value
  instance_type          = "t3.micro"
  vpc_security_group_ids = [aws_security_group.web.id]

  # The Academy instance profile lets the SSM agent register.
  iam_instance_profile = "LabInstanceProfile"

  # These tags are the contract with the dynamic inventory.
  # Do not change them.
  tags = {
    Name       = "acs730-a2-web-${count.index}"
    Project    = "acs730"
    Assignment = "assignment2"
    Role       = "web"
  }
}

output "web_public_ips" {
  value = aws_instance.web[*].public_ip
}

output "security_group_id" {
  value = aws_security_group.web.id
}
