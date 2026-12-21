terraform {
  required_version = ">= 1.11"

  required_providers {
    cloudflare = {
      source  = "cloudflare/cloudflare"
      version = "~> 5.30"
    }

    github = {
      source  = "integrations/github"
      version = "~> 6.13"
    }

    # Pre-1.0, so minor releases may break: allow patch updates only.
    keycard = {
      source  = "keycardai/keycard"
      version = "~> 0.11.0"
    }

    # Pinned exactly: this provider handles decrypted secrets.
    sops = {
      source  = "carlpett/sops"
      version = "1.4.1"
    }
  }
}
