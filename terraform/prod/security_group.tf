resource "aws_security_group" "app" {
  name        = "${var.project}-app"
  description = "App host: no inbound rules, outbound HTTPS only"
  vpc_id      = aws_vpc.main.id

  tags = { Name = "${var.project}-app-sg" }
}

# No ingress rules on purpose: access is through SSM only.

resource "aws_vpc_security_group_egress_rule" "https_out" {
  security_group_id = aws_security_group.app.id
  description       = "HTTPS to AWS APIs, ECR and package mirrors"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "0.0.0.0/0"
}
