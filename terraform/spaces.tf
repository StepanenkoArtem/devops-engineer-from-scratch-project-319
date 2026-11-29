resource "digitalocean_spaces_bucket" "bulletins" {
  name          = "${local.project}-app-prod"
  region        = var.region
  acl           = "private"
  force_destroy = false
}

resource "digitalocean_spaces_key" "bulletins" {
  name = local.project

  grant {
    bucket     = digitalocean_spaces_bucket.bulletins.name
    permission = "readwrite"
  }
}

