# =====================================================================
# The class server: Amazon Linux 2023 reached ONLY through SSM Session Manager.
# No SSH key, no inbound ports. You get a shell by signing in through
# Entra (with MFA) → AWS access portal → permission set → Session Manager.
# =====================================================================

data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

data "aws_vpc" "default" {
  default = true
}

data "aws_subnet" "server" {
  vpc_id            = data.aws_vpc.default.id
  availability_zone = var.server_availability_zone
  default_for_az    = true
}

resource "aws_iam_role" "server" {
  count = var.server_enabled ? 1 : 0

  name = "${var.name_prefix}-ServerRole"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

# The instance only needs to talk to SSM; it gets no other AWS permissions.
resource "aws_iam_role_policy_attachment" "server_ssm" {
  count = var.server_enabled ? 1 : 0

  role       = aws_iam_role.server[0].name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "server" {
  count = var.server_enabled ? 1 : 0

  name = "${var.name_prefix}-ServerProfile"
  role = aws_iam_role.server[0].name
}

resource "aws_security_group" "server" {
  count = var.server_enabled ? 1 : 0

  name        = "${var.name_prefix}-server"
  description = "No inbound. Outbound HTTPS so the SSM agent can reach AWS."
  vpc_id      = data.aws_vpc.default.id

  egress {
    description = "HTTPS to SSM endpoints and package repos"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_instance" "server" {
  count = var.server_enabled ? 1 : 0

  ami                         = data.aws_ssm_parameter.al2023.value
  instance_type               = var.server_instance_type
  subnet_id                   = data.aws_subnet.server.id
  vpc_security_group_ids      = [aws_security_group.server[0].id]
  iam_instance_profile        = aws_iam_instance_profile.server[0].name
  associate_public_ip_address = true # default VPC has no NAT; needed to reach SSM

  metadata_options {
    http_tokens = "required" # IMDSv2 only
  }

  root_block_device {
    encrypted   = true
    volume_size = 8
  }

  tags = {
    Name        = "${var.name_prefix}-SERVER01"
    Project     = var.server_tag_value
    Environment = "SEIR"
  }

  lifecycle {
    ignore_changes = [ami] # don't replace the box every time a new AMI ships
  }
}
