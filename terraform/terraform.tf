terraform {
  required_version = "~> 1.16.0"
  required_providers {
    digitalocean = {
      source  = "digitalocean/digitalocean"
      version = "~> 2.0"
    }
    doppler = {
      source  = "DopplerHQ/doppler"
      version = "~> 1.23"
    }
  }
}

