resource "aws_sns_topic" "alerts" {
  name              = "${var.project}-alerts"
  kms_master_key_id = aws_kms_key.sns.arn

  tags = local.common_tags
}

# ReadyReplicas is published once a minute by monitoring/publish-ready-replicas.sh.
resource "aws_cloudwatch_metric_alarm" "ready_replicas_low" {
  alarm_name          = "${var.project}-ready-replicas-low"
  alarm_description   = "acs730-web has fewer Ready Pods than the 2 it wants."
  namespace           = "ACS730/Final"
  metric_name         = "ReadyReplicas"
  dimensions = {
    Deployment = "acs730-web"
  }
  statistic           = "Minimum"
  period              = 60
  evaluation_periods  = 3
  threshold           = 2
  comparison_operator = "LessThanThreshold"
  treat_missing_data  = "breaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
  ok_actions          = [aws_sns_topic.alerts.arn]

  tags = local.common_tags
}

data "aws_caller_identity" "current" {}

resource "aws_kms_key" "sns" {
  description         = "Customer managed key for the alerts SNS topic"
  enable_key_rotation = true
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AccountAdmin"
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root" }
        Action    = "kms:*"
        Resource  = "*"
      },
      {
        Sid       = "CloudWatchAlarmsPublish"
        Effect    = "Allow"
        Principal = { Service = "cloudwatch.amazonaws.com" }
        Action    = ["kms:Decrypt", "kms:GenerateDataKey*"]
        Resource  = "*"
      }
    ]
  })

  tags = local.common_tags
}
