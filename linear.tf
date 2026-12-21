# Lets Keycard broker Linear tokens, so scripts and tools can call the Linear API
# with a LINEAR_API_KEY from `keycard run`.
#
# The Linear OAuth app is made by hand in Linear's settings, under API. Its
# callback URL must be https://<zone>.keycard.cloud/oauth/2/redirect.
#
# These are OAuth access tokens, not personal API keys. Send them as
# "Authorization: Bearer <token>". Tools that treat LINEAR_API_KEY as a personal
# key send it without "Bearer", and Linear rejects it.
#
# Like GitHub, Linear publishes no OIDC discovery document, so Keycard Console's
# "Test connection" always fails for this provider.

variable "linear_client_id" {
  description = "Client ID of the Linear OAuth app that Keycard uses. Set TF_VAR_linear_client_id in the 1Password Environment."
  type        = string
  sensitive   = true
}

variable "linear_client_secret" {
  description = "Client secret of the Linear OAuth app. Set TF_VAR_linear_client_secret in the 1Password Environment."
  type        = string
  sensitive   = true
}

# The client secret is stored in Terraform state.
resource "keycard_provider" "linear" {
  zone_id       = local.keycard_zone_id
  name          = "Linear"
  description   = "Linear OAuth 2.0 provider for API access"
  client_id     = var.linear_client_id
  client_secret = var.linear_client_secret

  oauth2 = {
    issuer = "https://linear.app"

    # Set explicitly: Linear publishes no OIDC discovery document.
    authorization_endpoint = "https://linear.app/oauth/authorize"
    token_endpoint         = "https://api.linear.app/oauth/token"
  }
}

resource "keycard_resource" "linear" {
  zone_id                = local.keycard_zone_id
  name                   = "Linear API"
  identifier             = "https://api.linear.app"
  credential_provider_id = keycard_provider.linear.id

  # Covers every URL under https://api.linear.app, including /graphql.
  prefix = true

  oauth2 = {
    # Linear separates scopes with commas, and Terraform can't set the provider's
    # scope_separator. One scope needs no separator, so this works either way.
    # Before adding a second scope, check the separator in the Keycard API.
    scopes = ["read"]
  }
}
