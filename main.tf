resource "aws_vpc" "cust_vpc" {
  
  cidr_block = var.vpc_cidr
  tags = {
    Name = "cust-vpc"
  }
}


resource "aws_subnet" "public-subnet1" {
  vpc_id = aws_vpc.cust_vpc.id
  cidr_block = var.public_subnet1_cidr
  availability_zone = "us-east-1a"
  tags = {
    Name = "public_subnet1"
  }
}

resource "aws_subnet" "public-subnet2" {
  vpc_id = aws_vpc.cust_vpc.id
  cidr_block = var.public_subnet2_cidr
  availability_zone = "us-east-1b"
  tags = {
    Name = "public_subnet2"
  }
}

resource "aws_subnet" "private-subnet1" {
  vpc_id = aws_vpc.cust_vpc.id
  cidr_block = var.private_subnet1_cidr
  availability_zone = "us-east-1a"
  tags = {
    Name = "private_subnet1"
  }
}

resource "aws_subnet" "private-subnet2" {
  vpc_id = aws_vpc.cust_vpc.id
  cidr_block = var.private_subnet2_cidr
  availability_zone = "us-east-1b"
  tags = {
    Name = "private_subnet2"
  }
}

resource "aws_subnet" "private-subnet3" {
  vpc_id = aws_vpc.cust_vpc.id
  cidr_block = "10.0.4.0/24"
  availability_zone = "us-east-1a"
  tags = {
    Name = "private_subnet3"
  }
}

resource "aws_subnet" "private-subnet4" {
  vpc_id = aws_vpc.cust_vpc.id
  cidr_block = "10.0.5.0/24"
  availability_zone = "us-east-1b"
  tags = {
    Name = "private_subnet4"
  }
}



resource "aws_internet_gateway" "three-tier-ig" {
    vpc_id = aws_vpc.cust_vpc.id
    tags = {
        Name = "3-tier-ig"
    }
}


resource "aws_route_table" "three-tier-pub-rt" {
    vpc_id = aws_vpc.cust_vpc.id
    tags = {
      Name = "3-tier-pub-rt"
    }
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.three-tier-ig.id
  }
}

resource "aws_route_table_association" "public-1a" {
    route_table_id = aws_route_table.three-tier-pub-rt.id 
    subnet_id = aws_subnet.public-subnet1.id
}

#  attaching pub-2b subnet to public route table
resource "aws_route_table_association" "public-2b" {
    route_table_id = aws_route_table.three-tier-pub-rt.id 
    subnet_id = aws_subnet.public-subnet2.id
}

resource "aws_instance" "public_server" {
  ami           = "ami-052064a798f08f0d3" # Amazon Linux 2 AMI
  instance_type = "t2.micro"
  subnet_id = aws_subnet.public-subnet1.id
  key_name               = "adt"
  vpc_security_group_ids = [aws_security_group.backend-server-sg.id]

    associate_public_ip_address = true

  
  tags = {
    Name = "public_server"
  }
}

# FRONTEND
resource "aws_instance" "frontend_server" {
  ami                    = "ami-052064a798f08f0d3"
  instance_type          = "t2.micro"
  subnet_id              = aws_subnet.private-subnet3.id
  key_name               = "adt"
  vpc_security_group_ids = [aws_security_group.backend-server-sg.id]

  user_data = <<-EOF
    #!/bin/bash
    yum -y update
    amazon-linux-extras enable nginx1
    yum -y install nginx
    systemctl enable nginx
    echo "frontend OK" > /usr/share/nginx/html/index.html
    systemctl restart nginx
  EOF

  tags = { Name = "frontend_server" }
}

# BACKEND
resource "aws_instance" "private_server" {
  ami                    = "ami-052064a798f08f0d3"
  instance_type          = "t2.micro"
  subnet_id              = aws_subnet.private-subnet1.id
  key_name               = "adt"
  vpc_security_group_ids = [aws_security_group.backend-server-sg.id]

  user_data = <<-EOF
    #!/bin/bash
    yum -y update
    amazon-linux-extras enable nginx1
    yum -y install nginx
    systemctl enable nginx
    echo "backend OK" > /usr/share/nginx/html/index.html
    systemctl restart nginx
  EOF

  tags = { Name = "private_server" }
}


#  creating elastic ip for nat gateway

resource "aws_eip" "eip" {
  
}

#  creating nat gateway
resource "aws_nat_gateway" "cust-nat" {
  subnet_id = aws_subnet.public-subnet1.id
  connectivity_type = "public"
  allocation_id = aws_eip.eip.id
  tags = {
    Name = "3-tier-nat"
  }
}

#  creating private route table 
resource "aws_route_table" "three-tier-prvt-rt" {
    vpc_id = aws_vpc.cust_vpc.id
    tags = {
      Name = "3-tier-privt-rt"
    }
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_nat_gateway.cust-nat.id
  }
}

resource "aws_route_table_association" "prvivate-3a" {
    route_table_id = aws_route_table.three-tier-prvt-rt.id
    subnet_id = aws_subnet.private-subnet1.id
}

#  attaching prvt-4b subnet to private route table
resource "aws_route_table_association" "prvivate-4b" {
    route_table_id = aws_route_table.three-tier-prvt-rt.id
    subnet_id = aws_subnet.private-subnet2.id
}


resource "aws_route_table_association" "prvivate-5b" {
    route_table_id = aws_route_table.three-tier-prvt-rt.id
    subnet_id = aws_subnet.private-subnet3.id
}

resource "aws_route_table_association" "prvivate-6b" {
    route_table_id = aws_route_table.three-tier-prvt-rt.id
    subnet_id = aws_subnet.private-subnet4.id
}


resource "aws_security_group" "backend-server-sg" {
  name        = "backend-server-sg"
  description = "Allow inbound traffic"
  vpc_id      = aws_vpc.cust_vpc.id
  depends_on = [ aws_vpc.cust_vpc ]

 ingress {
    description     = "http"
    from_port       = 80
    to_port         = 80
    protocol        = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
  ingress {
    description     = "ssh"
    from_port       = 22
    to_port         = 22
    protocol        = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "backend-server-sg"
  }
}

resource "aws_lb_target_group" "front_end" {
  name        = "frontend-tg"
  port        = 80
  protocol    = "HTTP"
  vpc_id      = aws_vpc.cust_vpc.id
  target_type = "instance"

  health_check {
    path                = "/"
    matcher             = "200-399"
    interval            = 30
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 2
  }
}

resource "aws_lb_target_group" "back_end" {
  name        = "backend-tg"
  port        = 80
  protocol    = "HTTP"
  vpc_id      = aws_vpc.cust_vpc.id
  target_type = "instance"

  health_check {
    path                = "/"
    matcher             = "200-399"
    interval            = 30
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 2
  }
}



resource "aws_lb" "frontend_end" {
  name               = "frontend-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.backend-server-sg.id]
  subnets            = [aws_subnet.public-subnet1.id, aws_subnet.public-subnet2.id]
  depends_on = [ aws_lb_target_group.front_end ]
  tags = {
    Name = "ALB-frontend"
  }
}

resource "aws_lb" "back_end" {
  name               = "backend-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.backend-server-sg.id]
  subnets            = [aws_subnet.public-subnet1.id, aws_subnet.public-subnet2.id]
  depends_on = [ aws_lb_target_group.back_end ]
  tags = {
    Name = "ALB-backend"
  }
}

resource "aws_lb_listener" "back_end" {
  load_balancer_arn = aws_lb.back_end.arn
  port              = "80"
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.back_end.arn
  }
  depends_on = [ aws_lb_target_group.back_end ]
}


resource "aws_lb_listener" "front_end" {
  load_balancer_arn = aws_lb.frontend_end.arn
  port              = "80"
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.front_end.arn
  }
  depends_on = [ aws_lb_target_group.front_end ]
}


resource "aws_lb_target_group_attachment" "frontend_ec2" {
  target_group_arn = aws_lb_target_group.front_end.arn
  target_id        = aws_instance.frontend_server.id
  port             = 80
}

resource "aws_lb_target_group_attachment" "backend_ec2" {
  target_group_arn = aws_lb_target_group.back_end.arn
  target_id        = aws_instance.private_server.id
  port             = 80
}
