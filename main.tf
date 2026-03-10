locals {
  name = "wp-template"
  tags = {
    Project     = "wordpress-lowcost-template"
    Environment = "dev"
    ManagedBy   = "terraform"
  }
}

data "aws_availability_zones" "available" {}

# VPC and networking (multi-AZ subnets for ALB and private compute while keeping overall cost low)
resource "aws_vpc" "main" {
  cidr_block = var.vpc_cidr
  tags       = merge(local.tags, { Name = "${local.name}-vpc" })
}

resource "aws_subnet" "public" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = var.public_subnet_cidr
  availability_zone       = data.aws_availability_zones.available.names[0]
  map_public_ip_on_launch = true
  tags                    = merge(local.tags, { Name = "${local.name}-public" })
}

# Second public subnet for ALB across AZs (keeps ALB resilient across two AZs)
resource "aws_subnet" "public_b" {
  vpc_id                 = aws_vpc.main.id
  cidr_block             = var.public_subnet_b_cidr
  availability_zone      = data.aws_availability_zones.available.names[1]
  map_public_ip_on_launch = true
  tags = merge(local.tags, { Name = "${local.name}-public-b" })
}

resource "aws_subnet" "private" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = var.private_subnet_cidr
  availability_zone = data.aws_availability_zones.available.names[0]
  tags              = merge(local.tags, { Name = "${local.name}-private" })
}

# Second private subnet so EC2 can be placed in multiple AZs (low-cost but more realistic)
resource "aws_subnet" "private_b" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = var.private_subnet_b_cidr
  availability_zone = data.aws_availability_zones.available.names[1]
  tags = merge(local.tags, { Name = "${local.name}-private-b" })
}

resource "aws_internet_gateway" "igw" {
  vpc_id = aws_vpc.main.id
  tags = merge(local.tags, { Name = "${local.name}-igw" })
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.igw.id
  }
  tags = merge(local.tags, { Name = "${local.name}-public-rt" })
}

resource "aws_route_table_association" "public_assoc" {
  subnet_id      = aws_subnet.public.id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table_association" "public_b_assoc" {
  subnet_id      = aws_subnet.public_b.id
  route_table_id = aws_route_table.public.id
}

# Single NAT Gateway keeps private subnets outbound-capable at lower cost than multi-NAT.
resource "aws_eip" "nat" {
  domain = "vpc"
  tags   = merge(local.tags, { Name = "${local.name}-nat-eip" })
}

resource "aws_nat_gateway" "nat" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.public.id

  depends_on = [aws_internet_gateway.igw]

  tags = merge(local.tags, { Name = "${local.name}-nat" })
}

resource "aws_route_table" "private" {
  vpc_id = aws_vpc.main.id
  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.nat.id
  }
  tags = merge(local.tags, { Name = "${local.name}-private-rt" })
}

resource "aws_route_table_association" "private_assoc" {
  subnet_id      = aws_subnet.private.id
  route_table_id = aws_route_table.private.id
}

resource "aws_route_table_association" "private_b_assoc" {
  subnet_id      = aws_subnet.private_b.id
  route_table_id = aws_route_table.private.id
}

# Security groups
resource "aws_security_group" "alb_sg" {
  name        = "${local.name}-alb-sg"
  description = "Allow HTTP and HTTPS from the world"
  vpc_id      = aws_vpc.main.id
  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
  ingress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
  egress { from_port = 0; to_port = 0; protocol = "-1"; cidr_blocks = ["0.0.0.0/0"] }
  tags = merge(local.tags, { Name = "${local.name}-alb-sg" })
}

resource "aws_security_group" "ec2_sg" {
  name   = "${local.name}-ec2-sg"
  vpc_id = aws_vpc.main.id
  description = "Allow traffic from ALB and outbound to RDS"
  ingress {
    from_port       = 80
    to_port         = 80
    protocol        = "tcp"
    security_groups = [aws_security_group.alb_sg.id]
  }
  egress { from_port = 0; to_port = 0; protocol = "-1"; cidr_blocks = ["0.0.0.0/0"] }
  tags = merge(local.tags, { Name = "${local.name}-ec2-sg" })
}

resource "aws_security_group" "rds_sg" {
  name   = "${local.name}-rds-sg"
  vpc_id = aws_vpc.main.id
  description = "Allow MySQL from EC2"
  ingress {
    from_port       = 3306
    to_port         = 3306
    protocol        = "tcp"
    security_groups = [aws_security_group.ec2_sg.id]
  }
  egress { from_port = 0; to_port = 0; protocol = "-1"; cidr_blocks = ["0.0.0.0/0"] }
  tags = merge(local.tags, { Name = "${local.name}-rds-sg" })
}

# ALB
resource "aws_lb" "alb" {
  name               = "${local.name}-alb"
  internal           = false
  load_balancer_type = "application"
  subnets            = [aws_subnet.public.id, aws_subnet.public_b.id]
  security_groups    = [aws_security_group.alb_sg.id]
  tags               = merge(local.tags, { Name = "${local.name}-alb" })
}

resource "aws_lb_target_group" "tg" {
  name     = "${local.name}-tg"
  port     = 80
  protocol = "HTTP"
  vpc_id   = aws_vpc.main.id
  health_check { path = "/" }
  tags = merge(local.tags, { Name = "${local.name}-tg" })
}

# Redirect HTTP -> HTTPS (requires a valid ACM certificate ARN placeholder)
resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.alb.arn
  port              = "80"
  protocol          = "HTTP"
  default_action {
    type = "redirect"
    redirect {
      port        = "443"
      protocol    = "HTTPS"
      status_code = "HTTP_301"
    }
  }
}

resource "aws_lb_listener" "https" {
  load_balancer_arn = aws_lb.alb.arn
  port              = "443"
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-2016-08"
  certificate_arn   = var.certificate_arn
  default_action { type = "forward"; target_group_arn = aws_lb_target_group.tg.arn }
}

# IAM role and instance profile for SSM and CloudWatch
resource "aws_iam_role" "ec2_role" {
  name = "${local.name}-ec2-role"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume_role.json
  tags = merge(local.tags, { Name = "${local.name}-ec2-role" })
}

data "aws_iam_policy_document" "ec2_assume_role" {
  statement { actions = ["sts:AssumeRole"]; principals { identifiers = ["ec2.amazonaws.com"]; type = "Service" } }
}

resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.ec2_role.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy_attachment" "cw_agent" {
  role       = aws_iam_role.ec2_role.name
  policy_arn = "arn:aws:iam::aws:policy/CloudWatchAgentServerPolicy"
}

resource "aws_iam_instance_profile" "ec2_profile" {
  name = "${local.name}-instance-profile"
  role = aws_iam_role.ec2_role.name
  tags = merge(local.tags, { Name = "${local.name}-instance-profile" })
}

# Launch template with user_data to install WordPress and SSM agent (SSM is usually preinstalled on Amazon Linux)
data "aws_ami" "amazon_linux" {
  most_recent = true
  owners      = ["amazon"]
  filter { name = "name"; values = ["amzn2-ami-hvm-*-x86_64-gp2"] }
}

resource "aws_launch_template" "lt" {
  name_prefix   = "${local.name}-lt-"
  image_id      = data.aws_ami.amazon_linux.id
  instance_type = var.instance_type
  vpc_security_group_ids = [aws_security_group.ec2_sg.id]
  iam_instance_profile { name = aws_iam_instance_profile.ec2_profile.name }

  user_data = base64encode(templatefile("${path.module}/cloud-init.tpl", {
    db_endpoint        = aws_db_instance.wp.address
    db_name            = var.db_name
    db_user            = var.db_username
    db_pass            = data.aws_ssm_parameter.db_pass.value
    auth_key           = random_password.wp_auth_key.result
    secure_auth_key    = random_password.wp_secure_auth_key.result
    logged_in_key      = random_password.wp_logged_in_key.result
    nonce_key          = random_password.wp_nonce_key.result
    auth_salt          = random_password.wp_auth_salt.result
    secure_auth_salt   = random_password.wp_secure_auth_salt.result
    logged_in_salt     = random_password.wp_logged_in_salt.result
    nonce_salt         = random_password.wp_nonce_salt.result
  }))

  tags = merge(local.tags, { Name = "${local.name}-lt" })
}

# Autoscaling group attached to the ALB target group
resource "aws_autoscaling_group" "asg" {
  name                 = "${local.name}-asg"
  max_size             = var.max_size
  min_size             = var.min_size
  desired_capacity     = var.desired_capacity
  launch_template {
    id      = aws_launch_template.lt.id
    version = "$Latest"
  }
  vpc_zone_identifier = [aws_subnet.private.id, aws_subnet.private_b.id]
  target_group_arns   = [aws_lb_target_group.tg.arn]

  dynamic "tag" {
    for_each = merge(local.tags, { Name = "${local.name}-instance" })
    content {
      key                 = tag.key
      value               = tag.value
      propagate_at_launch = true
    }
  }
}

# RDS MySQL (single-AZ for lower cost)
resource "aws_db_subnet_group" "rds" {
  name       = "${local.name}-rds-subnet"
  subnet_ids = [aws_subnet.private.id, aws_subnet.private_b.id]
  tags       = merge(local.tags, { Name = "${local.name}-rds-subnet" })
}

resource "aws_db_instance" "wp" {
  allocated_storage    = 20
  engine               = "mysql"
  engine_version       = "8.0"
  instance_class       = "db.t3.micro"
  db_name              = var.db_name
  username             = var.db_username
  password             = data.aws_ssm_parameter.db_pass.value
  skip_final_snapshot  = true
  publicly_accessible  = false
  db_subnet_group_name = aws_db_subnet_group.rds.name
  vpc_security_group_ids = [aws_security_group.rds_sg.id]
  tags = merge(local.tags, { Name = "${local.name}-rds" })
}

# CloudWatch log group for instance logs (agent will push logs if configured)
resource "aws_cloudwatch_log_group" "ec2_logs" {
  name              = "/${local.name}/ec2"
  retention_in_days = 14
  tags              = merge(local.tags, { Name = "${local.name}-ec2-logs" })
}

# Pull DB password from SSM Parameter Store (expects a SecureString)
data "aws_ssm_parameter" "db_pass" {
  name           = var.db_password_ssm_parameter
  with_decryption = true
}

# Generate WordPress salts using Terraform random provider (keeps them out of code)
resource "random_password" "wp_auth_key" { length = 64; special = true }
resource "random_password" "wp_secure_auth_key" { length = 64; special = true }
resource "random_password" "wp_logged_in_key" { length = 64; special = true }
resource "random_password" "wp_nonce_key" { length = 64; special = true }
resource "random_password" "wp_auth_salt" { length = 64; special = true }
resource "random_password" "wp_secure_auth_salt" { length = 64; special = true }
resource "random_password" "wp_logged_in_salt" { length = 64; special = true }
resource "random_password" "wp_nonce_salt" { length = 64; special = true }

# Basic CloudWatch alarms
resource "aws_cloudwatch_metric_alarm" "ec2_cpu_high" {
  alarm_name          = "${local.name}-ec2-high-cpu"
  statistic           = "Average"
  comparison_operator = "GreaterThanThreshold"
  threshold           = 80
  evaluation_periods  = 2
  period              = 300
  namespace           = "AWS/EC2"
  metric_name         = "CPUUtilization"
  dimensions = { AutoScalingGroupName = aws_autoscaling_group.asg.name }
  tags               = merge(local.tags, { Name = "${local.name}-ec2-high-cpu" })
}

resource "aws_cloudwatch_metric_alarm" "alb_unhealthy" {
  alarm_name         = "${local.name}-alb-unhealthy-hosts"
  namespace          = "AWS/ApplicationELB"
  metric_name        = "UnHealthyHostCount"
  statistic          = "Sum"
  comparison_operator = "GreaterThanThreshold"
  threshold          = 0
  period             = 300
  evaluation_periods = 2
  dimensions = {
    TargetGroup  = aws_lb_target_group.tg.arn_suffix
    LoadBalancer = aws_lb.alb.arn_suffix
  }
  tags = merge(local.tags, { Name = "${local.name}-alb-unhealthy-hosts" })
}
