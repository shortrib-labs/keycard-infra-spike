# Lets Keycard broker GitHub tokens, so gh, git and the Terraform GitHub provider can
# run with a GITHUB_TOKEN or GH_TOKEN from `keycard run`.
#
# The GitHub OAuth app itself is made by hand: GitHub has no API for OAuth apps.
# Its callback URL must be https://<zone>.keycard.cloud/oauth/2/redirect.
#
# Keycard Console's "Test connection" always fails for this provider. It requires
# OIDC discovery, and GitHub's sign-in is plain OAuth 2.0 with no discovery document.
# The endpoints below are what Keycard actually uses.

variable "github_client_id" {
  description = "Client ID of the GitHub OAuth app that Keycard uses. Set TF_VAR_github_client_id in the 1Password Environment."
  type        = string
  sensitive   = true
}

variable "github_client_secret" {
  description = "Client secret of the GitHub OAuth app. Set TF_VAR_github_client_secret in the 1Password Environment."
  type        = string
  sensitive   = true
}

# Both were created in Keycard Console on 2026-12-18. Once imported, these blocks
# can be removed.
import {
  to = keycard_provider.github
  id = "zones/${local.keycard_zone_id}/providers/orp7exdh61t4gz07bgu0fbtui9"
}

import {
  to = keycard_resource.github
  id = "zones/${local.keycard_zone_id}/resources/q7el8yscwwcj8bgc9zc69l03x2"
}

# The client secret is stored in Terraform state.
#
# GitHub separates scopes with commas. The API has scope_separator = "," for this
# provider, but the Terraform provider can't set it. Check that it survives the
# first apply before adding scopes to keycard_resource.github.
resource "keycard_provider" "github" {
  zone_id       = local.keycard_zone_id
  name          = "GitHub"
  description   = "GitHub OAuth 2.0 provider for repository and API access"
  client_id     = var.github_client_id
  client_secret = var.github_client_secret

  oauth2 = {
    issuer = "https://github.com"

    # Set explicitly: GitHub publishes no OIDC discovery document.
    authorization_endpoint = "https://github.com/login/oauth/authorize"
    token_endpoint         = "https://github.com/login/oauth/access_token"
  }
}

resource "keycard_resource" "github" {
  zone_id                = local.keycard_zone_id
  name                   = "GitHub API"
  identifier             = "https://api.github.com"
  credential_provider_id = keycard_provider.github.id

  # Covers every URL under https://api.github.com.
  prefix = true

  # No scopes, as created: tokens can read public data and the signed-in user's
  # profile, but not private repositories or organization settings.
}
