data "aws_ami" "al2023" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-x86_64"]
  }

  filter {
    name   = "architecture"
    values = ["x86_64"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

resource "aws_instance" "app" {
  ami                                  = data.aws_ami.al2023.id
  instance_type                        = "t3.micro"
  subnet_id                            = aws_subnet.public.id
  vpc_security_group_ids               = [aws_security_group.app.id]
  iam_instance_profile                 = aws_iam_instance_profile.app_host.name
  associate_public_ip_address          = true
  instance_initiated_shutdown_behavior = "terminate"
  user_data                            = file("${path.module}/user_data.sh")
  user_data_replace_on_change          = true

  depends_on = [
    aws_ssm_parameter.db_password,
    aws_ssm_parameter.schema_sql,
    aws_iam_role_policy.read_config,
    aws_iam_role_policy.ecr_pull,
    aws_iam_role_policy_attachment.ssm_core,
  ]

  # Standard credits: no surprise CPU-credit charges
  credit_specification {
    cpu_credits = "standard"
  }

  # IMDSv2 only
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  root_block_device {
    volume_type           = "gp3"
    volume_size           = 8
    encrypted             = true
    delete_on_termination = true
  }

  volume_tags = {
    Name    = "${var.project}-root"
    Project = var.project
    Stack   = "prod"
  }

  tags = { Name = "${var.project}-app" }
}

