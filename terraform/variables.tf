variable "do_token" {
  type        = string
  description = "DigitalOcean Token"
  sensitive   = true
  ephemeral   = true
}

variable "region" {
  type        = string
  description = "Region for the application infrastructure"
  default     = "lon1"
}

variable "spaces_secret_key" {
  type        = string
  description = "Secret of the full access Spaces key the provider uses to manage buckets. It covers every bucket in the account."
  sensitive   = true
  ephemeral   = true
}

variable "spaces_access_id" {
  type        = string
  description = "Access key ID of the full access Spaces key the provider uses to manage buckets."
}

variable "doppler_token" {
  type        = string
  description = "Doppler personal token the provider uses to manage the project, its environments and secrets."
  sensitive   = true
  ephemeral   = true
}
