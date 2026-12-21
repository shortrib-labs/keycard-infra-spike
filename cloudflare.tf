# Lets Keycard broker Cloudflare API tokens, so wrangler can run with a
# CLOUDFLARE_API_TOKEN from `keycard run`.
#
# keycard.toml can name a resource but not scopes, so each access tier is its own
# Keycard resource. cloudflare_policy.tf decides who may use which tier.

variable "cloudflare_account_id" {
  description = "Cloudflare account that owns the OAuth client. Only its members can authorize a private client."
  type        = string
}

locals {
  keycard_zone_id = "hrlw48pl49z9x55u3a2kremvhe"

  # Everything Cloudflare offers a third-party client. The client can hold all of
  # it because each tier requests, and policy permits, only that tier's scopes.
  cloudflare_offered_scopes = [
    for id in data.cloudflare_oauth_scopes.available.result[*].id : id
    if strcontains(id, ".")
  ]

  cloudflare_wanted_read = [
    "account-settings.read",
    "account-analytics.read",
    "ai.read",
    "ai-search.read",
    "aig.read",
    "artifacts.read",
    "browser-rendering.read",
    "challenge-widgets.read",
    "cloudchamber.read",
    "connectivity-directory.read",
    "containers.read",
    "d1.read",
    "dns.read",
    "email-routing-address.read",
    "email-routing-rule.read",
    "email-sending.read",
    "flagship.read",
    "images.read",
    "k2.read",
    "memberships.read",
    "page.read",
    "pipelines.read",
    "queues.read",
    "r2-catalog.read",
    "secrets-store.read",
    "ssl-and-certificates.read",
    "user-details.read",
    "vectorize.read",
    "workers-ci.read",
    "workers-kv-storage.read",
    "workers-observability.read",
    "workers-r2.read",
    "workers-routes.read",
    "workers-scripts.read",
    "workers-tail.read",
    "zone.read",
  ]

  # Ships code, and points names at it.
  cloudflare_wanted_deploy = concat(local.cloudflare_wanted_read, [
    "cloudchamber.write",
    "containers.write",
    # DNS records, so infrastructure projects can publish their own names, such as
    # secrets-platform's A record. This covers every record in every zone the user
    # can reach, not just new ones.
    "dns.write",
    "page.write",
    "workers-ci.write",
    "workers-routes.write",
    "workers-scripts.write",
  ])

  # Can change or delete data, secrets and shared configuration.
  cloudflare_wanted_admin = concat(local.cloudflare_wanted_deploy, [
    "agent-memory.write",
    "ai.write",
    "ai-search.run",
    "ai-search.write",
    "aig.run",
    "aig.write",
    "artifacts.write",
    "browser-rendering.write",
    "challenge-widgets.write",
    "connectivity-directory.admin",
    "d1.write",
    "email-routing-address.write",
    "email-routing-rule.write",
    "email-sending.write",
    "flagship.write",
    "images.write",
    "k2.write",
    "pipelines.write",
    "queues.write",
    "r2-catalog.write",
    "secrets-store.write",
    "ssl-and-certificates.write",
    "vectorize.write",
    "workers-kv-storage.write",
    "workers-observability.write",
    "workers-r2-bucket-item.read",
    "workers-r2-bucket-item.write",
    "workers-r2.write",
  ])

  # Leaves out anything Cloudflare does not offer, so that one unavailable
  # product does not block the rest. See the cloudflare_unavailable_scopes output.
  cloudflare_tiers = {
    for tier, wanted in {
      read   = local.cloudflare_wanted_read
      deploy = local.cloudflare_wanted_deploy
      admin  = local.cloudflare_wanted_admin
    } : tier => sort(setintersection(wanted, local.cloudflare_offered_scopes))
  }
}

data "cloudflare_oauth_scopes" "available" {}

output "cloudflare_unavailable_scopes" {
  description = "Scopes the tiers ask for that Cloudflare does not offer. Tiers are applied without them."
  value       = sort(setsubtract(local.cloudflare_wanted_admin, local.cloudflare_offered_scopes))
}

# The client secret is stored in Terraform state.
resource "cloudflare_oauth_client" "keycard" {
  account_id                 = var.cloudflare_account_id
  client_name                = "Keycard"
  response_types             = ["code"]
  grant_types                = ["authorization_code", "refresh_token"]
  token_endpoint_auth_method = "client_secret_post"
  redirect_uris              = ["https://${local.keycard_zone_id}.keycard.cloud/oauth/2/redirect"]

  # Scopes outside the read tier are optional so that a tier can be authorized
  # without them.
  #
  # Cloudflare appends offline_access itself. Listing it last keeps plans clean.
  scopes          = concat(sort(local.cloudflare_offered_scopes), ["offline_access"])
  optional_scopes = sort(setsubtract(local.cloudflare_offered_scopes, local.cloudflare_tiers.read))

  lifecycle {
    # Provider 5.30 fills in oauth_client_id after create. Without ignoring it,
    # every plan would replace the client to set it back to null.
    #
    # The client is private, so only members of the account can authorize it.
    # Provider 5.30 accepts only "public" for visibility, so it can't be set
    # here, and leaving it out makes every plan try to clear it.
    ignore_changes = [oauth_client_id, visibility]

    precondition {
      condition = alltrue([
        for id in ["account-settings.read", "workers-scripts.read", "workers-scripts.write"] :
        contains(local.cloudflare_offered_scopes, id)
      ])
      error_message = "Cloudflare does not offer the scopes wrangler needs to deploy a Worker."
    }
  }
}

resource "keycard_provider" "cloudflare" {
  zone_id       = local.keycard_zone_id
  name          = "Cloudflare"
  client_id     = cloudflare_oauth_client.keycard.client_id
  client_secret = cloudflare_oauth_client.keycard.client_secret

  oauth2 = {
    issuer = "https://dash.cloudflare.com"

    # Set explicitly because Keycard's discovery fails: Cloudflare serves an HTML
    # page at /.well-known/oauth-authorization-server.
    authorization_endpoint = "https://dash.cloudflare.com/oauth2/auth"
    token_endpoint         = "https://dash.cloudflare.com/oauth2/token"
  }
}

resource "keycard_resource" "cloudflare" {
  for_each = local.cloudflare_tiers

  zone_id                = local.keycard_zone_id
  name                   = "Cloudflare (${each.key})"
  identifier             = "urn:shortrib-io:resource:cloudflare:${each.key}"
  credential_provider_id = keycard_provider.cloudflare.id

  oauth2 = {
    # offline_access gets Keycard a refresh token.
    scopes = concat(each.value, ["offline_access"])
  }
}
