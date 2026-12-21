# Reads CLOUDFLARE_API_TOKEN from the environment. The token needs OAuth Clients Write.
provider "cloudflare" {}

# Reads GITHUB_OWNER and GITHUB_TOKEN from the environment.
provider "github" {}

# Set TF_VAR_keycard_client_id and TF_VAR_keycard_client_secret, not
# KEYCARD_CLIENT_ID and KEYCARD_CLIENT_SECRET. The Keycard CLI also reads those
# two names: with them set, `keycard run` authenticates as this application
# rather than as you, and every credential exchange fails with invalid_client.
variable "keycard_client_id" {
  description = "Client ID of the Keycard application Terraform uses."
  type        = string
  sensitive   = true
}

variable "keycard_client_secret" {
  description = "Client secret of the Keycard application Terraform uses."
  type        = string
  sensitive   = true
}

provider "keycard" {
  client_id     = var.keycard_client_id
  client_secret = var.keycard_client_secret
}

provider "sops" {}
