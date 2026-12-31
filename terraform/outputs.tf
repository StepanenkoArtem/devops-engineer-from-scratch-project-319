output "cluster_id" {
  description = "DOKS cluster ID. Pass it to `doctl kubernetes cluster kubeconfig save` for personal kubectl access."
  value       = digitalocean_kubernetes_cluster.bulletins.id
}

output "kubeconfig" {
  description = "Admin kubeconfig for automation. Its token expires in 7 days; re-run apply to refresh it. People should use doctl instead."
  value       = digitalocean_kubernetes_cluster.bulletins.kube_config[0].raw_config
  sensitive   = true
}

output "node_pool_id" {
  description = "ID of the cluster's default node pool."
  value       = digitalocean_kubernetes_cluster.bulletins.node_pool[0].id
}

output "database_host" {
  description = "Private host of the database cluster in the VPC. Only the DOKS cluster can reach it."
  value       = local.db_host
}

output "database_port" {
  description = "Port of the database cluster. Connections must use TLS."
  value       = local.db_port
}

output "app_database_name" {
  description = "Name of the app database inside the cluster."
  value       = local.db_name
}

output "app_database_user" {
  description = "Database user the app connects as. It has the normal role, not the doadmin admin role."
  value       = digitalocean_database_user.bulletins.name
}

output "app_database_password" {
  description = "Password of the app database user. It sits in the state in plain text, like the kubeconfig."
  value       = digitalocean_database_user.bulletins.password
  sensitive   = true
}

output "admin_database_user" {
  description = "Admin user of the database cluster. Only the grant Job connects as it; the app never gets it."
  value       = digitalocean_database_cluster.bulletins.user
}

output "admin_database_password" {
  description = "Password of the database admin user. It sits in the state in plain text, like the app password."
  value       = digitalocean_database_cluster.bulletins.password
  sensitive   = true
}

output "app_spaces_region" {
  description = "Region of the app Spaces bucket."
  value       = digitalocean_spaces_bucket.bulletins.region
}

output "app_spaces_bucket" {
  description = "Name of the app Spaces bucket. The bucket is private, so the app hands out presigned URLs."
  value       = digitalocean_spaces_bucket.bulletins.name
}

output "app_spaces_endpoint" {
  description = "Regional Spaces endpoint as a bare FQDN, with no bucket name and no scheme. S3 clients need it with https:// in front."
  value       = digitalocean_spaces_bucket.bulletins.endpoint
}

output "app_spaces_access_id" {
  description = "Access key ID of the app Spaces key, which has readwrite on the app bucket only. It is not a secret: every presigned URL carries it."
  value       = digitalocean_spaces_key.bulletins.access_key
}

output "app_spaces_secret_key" {
  description = "Secret of the app Spaces key. It sits in the state in plain text, like the database password."
  value       = digitalocean_spaces_key.bulletins.secret_key
  sensitive   = true
}

output "doppler_config_id" {
  description = "Doppler config that holds the app secrets, as <project>.<config>. It stands in for the Lockbox secret ID."
  value       = doppler_environment.bulletins.id
}

output "grafana_cloud_token" {
  description = "Token the monitoring agent sends metrics and logs with. It is write-only and sits in the state in plain text."
  value       = doppler_secret.grafana_cloud_token.value
  sensitive   = true
}

locals {
  db_host = digitalocean_database_cluster.bulletins.private_host
  db_port = digitalocean_database_cluster.bulletins.port
  db_name = digitalocean_database_db.bulletins.name
}
