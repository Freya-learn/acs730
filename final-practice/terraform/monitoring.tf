resource "aws_sns_topic" "alerts" {
  name              = "${var.project}-alerts"
  kms_master_key_id = "alias/aws/sns"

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
