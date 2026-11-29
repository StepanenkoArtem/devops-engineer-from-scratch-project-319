
resource "doppler_project" "bulletins" {
  name        = local.project
  description = "Bulletins Project"
}

resource "doppler_environment" "bulletins" {
  project = doppler_project.bulletins.name
  slug    = local.environment
  name    = "Bulletins Project"
}

resource "doppler_secret" "db_password" {
  project = doppler_project.bulletins.name
  config  = doppler_environment.bulletins.slug
  name    = "DB_PASSWORD"
  value   = digitalocean_database_user.bulletins.password
}

resource "doppler_secret" "spaces_secret_key" {
  project = doppler_project.bulletins.name
  config  = doppler_environment.bulletins.slug
  name    = "SPACES_SECRET_KEY"
  value   = digitalocean_spaces_key.bulletins.secret_key
}

locals {
  environment = "prod"
}
