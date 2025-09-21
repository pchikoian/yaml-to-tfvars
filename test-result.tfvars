# Generated from sample-config.yaml
# Date: Sun Sep 21 10:20:38 CST 2025

environment = "production"

region = "us-west-2"

instance_count = 3

enable_monitoring = true

backup_retention_days = 30

tags = {
  Environment = "production"
  Team = "platform"
  Project = "web-app"
}

instance_types = ["t3.medium", "t3.large", "m5.xlarge"]

database = {
  engine = "postgresql"
  version = "13.7"
  instance_class = "db.t3.micro"
  allocated_storage = 20
  backup_window = "03:00-04:00"
}

network = {
  vpc_cidr = "10.0.0.0/16"
  subnets = {
    public = ["10.0.1.0/24", "10.0.2.0/24"]
    private = ["10.0.10.0/24", "10.0.20.0/24"]
  }
}

