# 3-tier-project
Three-Tier VPC with ALB(s), EC2 (frontend & backend), NAT, and routing

This README explains what each Terraform resource block does, how the pieces fit together, and how to deploy, test, and troubleshoot. It matches the code you pasted (resource names and structure).

High-level architecture

VPC (10.0.0.0/16) with:

2 public subnets (for ALBs / bastion)

4 private subnets (app tiers: private-subnet1..4)

Internet Gateway for public egress.

NAT Gateway in a public subnet for private instances’ egress (yum, updates).

Route tables:

Public RT → default route to IGW

Private RT → default route to NAT

Security Group (simplified in your code as a single SG) allowing HTTP/SSH.

Three EC2 instances:

public_server (public subnet) — can act as bastion

frontend_server (private subnet) — serves “frontend OK” via NGINX

private_server (private subnet) — serves “backend OK” via NGINX

Two ALBs (Application Load Balancers):

frontend-alb → forwards to frontend-tg → frontend_server

backend-alb → forwards to backend-tg → private_server

Health checks on both Target Groups (/ expecting HTTP 200–399).

Tip: For production, split the single SG into ALB SG (open 80 to world) and App SG (allow 80 only from ALB SG). I note where to do that below.

How to deploy
terraform init
terraform validate
terraform plan
terraform apply -auto-approve


After apply, find your ALB DNS names in the AWS Console → EC2 → Load Balancers, or add outputs:

output "frontend_alb_dns" { value = aws_lb.frontend_end.dns_name }
output "backend_alb_dns"  { value = aws_lb.back_end.dns_name }


Test in a browser/curl:

http://<frontend_alb_dns>/   # should show: frontend OK
http://<backend_alb_dns>/    # should show: backend OK

Variables referenced

var.vpc_cidr — e.g., "10.0.0.0/16"

var.public_subnet1_cidr — e.g., "10.0.0.0/24"

var.public_subnet2_cidr — e.g., "10.0.1.0/24"

var.private_subnet1_cidr — e.g., "10.0.2.0/24"

var.private_subnet2_cidr — e.g., "10.0.3.0/24"

private-subnet3 and private-subnet4 are hard-coded as 10.0.4.0/24 and 10.0.5.0/24 in your file.

Resource-by-resource explanation
VPC
resource "aws_vpc" "cust_vpc" {
  cidr_block = var.vpc_cidr
  tags = { Name = "cust-vpc" }
}


Creates an isolated Virtual Private Cloud with your CIDR. All subnets, routes, IGW, NAT, and ALBs live inside this VPC.

Subnets
resource "aws_subnet" "public-subnet1"  { ... }  # us-east-1a
resource "aws_subnet" "public-subnet2"  { ... }  # us-east-1b
resource "aws_subnet" "private-subnet1" { ... }  # us-east-1a
resource "aws_subnet" "private-subnet2" { ... }  # us-east-1b
resource "aws_subnet" "private-subnet3" { ... }  # 10.0.4.0/24
resource "aws_subnet" "private-subnet4" { ... }  # 10.0.5.0/24


Public subnets: place internet-facing resources (ALB ENIs, bastion).
Best practice: set map_public_ip_on_launch = true so instances launched here automatically get a public IP.

Private subnets: no direct inbound from the internet. App/DB instances live here; they egress via NAT.

Internet Gateway
resource "aws_internet_gateway" "three-tier-ig" {
  vpc_id = aws_vpc.cust_vpc.id
  tags = { Name = "3-tier-ig" }
}


Attaches an IGW to the VPC for outbound internet from public subnets and for public ALB ingress.

Public route table (and associations)
resource "aws_route_table" "three-tier-pub-rt" {
  vpc_id = aws_vpc.cust_vpc.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.three-tier-ig.id
  }
}
resource "aws_route_table_association" "public-1a" { ... }
resource "aws_route_table_association" "public-2b" { ... }


Creates a route table with a default route (0.0.0.0/0) to the IGW and associates it with both public subnets. This makes those subnets “public.”

NAT Gateway (+ EIP)
resource "aws_eip" "eip" { }
resource "aws_nat_gateway" "cust-nat" {
  subnet_id       = aws_subnet.public-subnet1.id
  connectivity_type = "public"
  allocation_id   = aws_eip.eip.id
  tags = { Name = "3-tier-nat" }
}


Allocates an Elastic IP and creates a NAT Gateway in a public subnet, so private subnets can reach the internet (e.g., OS/package updates) without exposing themselves.

Tip: add domain = "vpc" inside aws_eip for clarity on VPC-scoped EIPs.

Private route table (and associations)
resource "aws_route_table" "three-tier-prvt-rt" {
  vpc_id = aws_vpc.cust_vpc.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_nat_gateway.cust-nat.id
  }
}
# associations:
resource "aws_route_table_association" "prvivate-3a" { ... }
resource "aws_route_table_association" "prvivate-4b" { ... }
resource "aws_route_table_association" "prvivate-5b" { ... }
resource "aws_route_table_association" "prvivate-6b" { ... }


Creates a private route table with a default route to the NAT and associates it with all private subnets so they can egress the internet safely.

Security Group (simplified single SG)
resource "aws_security_group" "backend-server-sg" {
  name = "backend-server-sg"
  vpc_id = aws_vpc.cust_vpc.id

  ingress { from_port=80 to_port=80 protocol="tcp" cidr_blocks=["0.0.0.0/0"] }
  ingress { from_port=22 to_port=22 protocol="tcp" cidr_blocks=["0.0.0.0/0"] }
  egress  { from_port=0 to_port=0 protocol="-1" cidr_blocks=["0.0.0.0/0"] }
}


Allows HTTP(80) and SSH(22) from anywhere (good for demos, not prod).
Best practice is to split this into:

ALB SG: inbound 80 from world.

App SG: inbound 80 only from ALB SG; SSH only from your IP or via bastion SG.

EC2 instances
Public server (bastion / public box)
resource "aws_instance" "public_server" {
  ami  = "ami-052064a798f08f0d3"
  instance_type = "t2.micro"
  subnet_id = aws_subnet.public-subnet1.id
  key_name  = "adt"
  vpc_security_group_ids = [aws_security_group.backend-server-sg.id]
  associate_public_ip_address = true
  tags = { Name = "public_server" }
}


Lives in public subnet with public IP.

You can SSH here using your adt.pem and then SSH to private instances using private IPs.

Frontend server (private, with NGINX via user_data)
resource "aws_instance" "frontend_server" {
  subnet_id = aws_subnet.private-subnet3.id
  ...
  user_data = <<-EOF
    #!/bin/bash
    yum -y update
    amazon-linux-extras enable nginx1
    yum -y install nginx
    systemctl enable nginx
    echo "frontend OK" > /usr/share/nginx/html/index.html
    systemctl restart nginx
  EOF
}


In a private subnet (no public IP).

Installs & starts NGINX listening on port 80, returning “frontend OK” on /.

Target of the frontend-tg.

Backend server (private, with NGINX via user_data)
resource "aws_instance" "private_server" {
  subnet_id = aws_subnet.private-subnet1.id
  ...
  user_data = <<-EOF
    #!/bin/bash
    yum -y update
    amazon-linux-extras enable nginx1
    yum -y install nginx
    systemctl enable nginx
    echo "backend OK" > /usr/share/nginx/html/index.html
    systemctl restart nginx
  EOF
}


In a private subnet.

Installs & starts NGINX on port 80, returning “backend OK” on /.

Target of the backend-tg.

Target Groups (with health checks)
resource "aws_lb_target_group" "front_end" {
  name = "frontend-tg"
  port = 80
  protocol = "HTTP"
  vpc_id = aws_vpc.cust_vpc.id
  target_type = "instance"
  health_check {
    path = "/"
    matcher = "200-399"
    interval = 30
    timeout  = 5
    healthy_threshold = 2
    unhealthy_threshold = 2
  }
}
resource "aws_lb_target_group" "back_end" { ... }  # identical for backend


Defines where the ALB forwards traffic.

Health checks call GET / on port 80; NGINX returns 200 with the text you wrote.

If your app listens on 5000 instead of 80, change port in TG and the attachment to 5000 and open that in SG (or keep NGINX on 80 to reverse-proxy 5000).

Application Load Balancers
resource "aws_lb" "frontend_end" {
  name               = "frontend-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.backend-server-sg.id]
  subnets            = [aws_subnet.public-subnet1.id, aws_subnet.public-subnet2.id]
}
resource "aws_lb" "back_end" { ... }  # same for backend ALB


Two ALBs, both internet-facing (internal=false), placed in the two public subnets.

They each get a DNS name after provisioning.

Best practice: use a dedicated ALB SG instead of the all-open SG you reuse here.

Listeners (HTTP 80 → Target Groups)
resource "aws_lb_listener" "front_end" {
  load_balancer_arn = aws_lb.frontend_end.arn
  port = "80"
  protocol = "HTTP"
  default_action { type = "forward" target_group_arn = aws_lb_target_group.front_end.arn }
}
resource "aws_lb_listener" "back_end" { ... }  # same for backend


Each ALB listens on port 80 and forwards to its TG.

You can add HTTPS later with ACM certificates and a 443 listener.

Target Group Attachments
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


Registers each EC2 instance as a target in its TG on the specified port.

Testing & verification
Check instance services

From the bastion (public_server) or SSM:

# On frontend_server
curl -i http://127.0.0.1/      # expect 200 and "frontend OK"

# On private_server
curl -i http://127.0.0.1/      # expect 200 and "backend OK"

Check target health
aws elbv2 describe-target-health --target-group-arn <frontend_tg_arn>
aws elbv2 describe-target-health --target-group-arn <backend_tg_arn>


Expect state: healthy after ~60–90 seconds.

Access ALBs

Open:

http://<frontend_alb_dns>/
http://<backend_alb_dns>/

SSH via bastion to private instances

SSH to public_server using your adt.pem:

ssh -i adt.pem ec2-user@<public_server_public_ip>


From bastion, SSH to private IP of frontend/backend:

ssh -i adt.pem ec2-user@10.0.4.x   # frontend_server private IP
ssh -i adt.pem ec2-user@10.0.2.x   # private_server private IP


Don’t try to SSH to private instances’ public IPs; they don’t have any (by design).

Hardening & best practices (optional improvements)

Split Security Groups:

ALB SG: inbound 80 from 0.0.0.0/0

App SG: inbound 80 only from ALB SG; SSH only from your office IP or bastion SG.

Public subnets: set map_public_ip_on_launch = true.

Least privilege: narrow SSH ingress CIDR.

HTTPS: Add ACM cert + 443 listener; redirect 80→443.

High availability: spread EC2s across AZs; use ASG + LT.

Observability: enable ALB access logs to S3; CloudWatch metrics/alarms.

Common issues & fixes

Targets Unhealthy:

Nothing listening on TG port or / returns non-2xx → ensure NGINX/app starts and serves 200 on /.

SG mismatch → instance SG must allow ALB SG on target port.

Wrong TG port (e.g., app on 5000, TG at 80) → align or add NGINX reverse proxy.

Can’t SSH to private instance:

Use bastion → private IP; allow SSH from bastion SG in the app SG.

ALB DNS shows 503:

Targets unhealthy; check health checks and instance service.

Public instances without public IP:

Ensure public subnets have map_public_ip_on_launch = true, or set associate_public_ip_address = true on the instance.

Destroy
terraform destroy


NAT Gateways cost money while running. Destroy when you finish testing.









![alt text](image.png)
![alt text](image-1.png)
![alt text](image-2.png)
![alt text](image-3.png)
![alt text](image-4.png)
![alt text](image-5.png)
![alt text](image-6.png)
![alt text](image-7.png)
![alt text](image-8.png)
![alt text](image-9.png)
![alt text](image-10.png)
![alt text](image-11.png)
![alt text](image-12.png)