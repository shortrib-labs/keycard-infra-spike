# OpenBao on secrets-platform (https://secrets.lymanthorndike.co). People sign in
# to it through Keycard, and only members of the vault-admin group may.
#
# Until 2026-12-19, Keycard's vault held OpenBao's root token and handed it out as
# VAULT_TOKEN. That resource is gone: OpenBao now issues its own short-lived
# tokens to people Keycard signs in.

locals {
  openbao_address = "https://secrets.lymanthorndike.co"

  # Keycard user IDs, from `keycard agent api '/zones/{zone}/users'`.
  vault_admins = ["9tph3l3zxx86zoh0gg8gbyhsoj"]
}

resource "keycard_group" "vault_admin" {
  zone_id    = local.keycard_zone_id
  name       = "Vault admin"
  identifier = "vault-admin"
}

resource "keycard_group_member" "vault_admin" {
  for_each = toset(local.vault_admins)

  zone_id  = local.keycard_zone_id
  group_id = keycard_group.vault_admin.id
  user_id  = each.value
}

resource "keycard_policy" "vault" {
  zone_id     = local.keycard_zone_id
  name        = "vault"
  description = "Limits signing in to OpenBao to members of the vault-admin group"
}

resource "keycard_policy_version" "vault" {
  zone_id        = local.keycard_zone_id
  policy_id      = keycard_policy.vault.id
  schema_version = local.policy_schema_version

  cedar = <<-CEDAR
    @description("Permit members of the ${keycard_group.vault_admin.identifier} group to sign in to OpenBao.")
    permit (
      principal in Keycard::Group::"${keycard_group.vault_admin.identifier}",
      action,
      resource
    )
    when { resource.identifier == "${keycard_application.openbao.identifier}" };
  CEDAR

  lifecycle {
    create_before_destroy = true
  }
}

# OpenBao signs people in with Keycard: its `keycard` OIDC auth method
# (secrets-platform/config) sends the browser here, and Keycard returns an ID
# token. `bao login -method=oidc -path=keycard` and the Terraform Vault provider's
# auth_login_oidc both use it, and both listen on localhost:8250.
resource "keycard_application" "openbao" {
  zone_id     = local.keycard_zone_id
  name        = "OpenBao"
  description = "Signs people in to OpenBao on secrets-platform"
  identifier  = "urn:shortrib-io:application:openbao"

  oauth2 = {
    redirect_uris = [
      "http://localhost:8250/oidc/callback",
      "${local.openbao_address}/ui/vault/auth/keycard/oidc/callback",
    ]
  }
}

# Keycard returns the secret only when it creates it, so Terraform state is the
# only copy. Copy both outputs into secrets-platform's 1Password Environment as
# TF_VAR_keycard_oidc_client_id and TF_VAR_keycard_oidc_client_secret.
resource "keycard_application_client_secret" "openbao" {
  zone_id        = local.keycard_zone_id
  application_id = keycard_application.openbao.id
}

output "openbao_oidc_client_id" {
  value     = keycard_application_client_secret.openbao.client_id
  sensitive = true
}

output "openbao_oidc_client_secret" {
  value     = keycard_application_client_secret.openbao.client_secret
  sensitive = true
}

# Infrastructure as code: Tessl runs and GitHub Actions apply secrets-platform's
# config. They have no browser, so they prove who they are with their platform's
# OIDC token, exchange it with Keycard for a token addressed to OpenBao, and log
# in to OpenBao's `keycard` auth method with it (role iac):
#
#   curl -sS "$ZONE/oauth/2/token" \
#     -d grant_type=client_credentials \
#     -d client_assertion_type=urn:ietf:params:oauth:client-assertion-type:jwt-bearer \
#     --data-urlencode "client_assertion=$PLATFORM_TOKEN" \
#     --data-urlencode "client_id=<the platform's client ID, an output below>" \
#     --data-urlencode "resource=https://secrets.lymanthorndike.co"
#
# GitHub Actions can use keycardai/gha-keycard-auth instead.
#
# Keycard signs the token itself (the zone's STS), with aud set to OpenBao's URL
# and sub to the application's identifier (its URN, not its ID). Keycard's managed default-app-direct-access policy
# lets an application acting as itself reach its dependencies, so the dependency
# below is the grant. Tessl Factory's issuer is denied it, because it's in
# admin_resources.

data "keycard_provider" "zone_sts" {
  zone_id    = local.keycard_zone_id
  identifier = local.zone_url
}

resource "keycard_resource" "openbao" {
  zone_id                = local.keycard_zone_id
  name                   = "OpenBao"
  description            = "Tokens Keycard signs for logging in to OpenBao's keycard auth method"
  identifier             = local.openbao_address
  credential_provider_id = data.keycard_provider.zone_sts.id

  # Only long enough to log in: OpenBao's own token lasts the run.
  credential_lifetime_seconds = 300
}

resource "keycard_application" "secrets_platform_iac" {
  zone_id     = local.keycard_zone_id
  name        = "secrets-platform IaC"
  description = "Tessl runs and GitHub Actions that apply secrets-platform's OpenBao config"
  identifier  = "urn:shortrib-io:application:secrets-platform-iac"
}

resource "keycard_application_dependency" "secrets_platform_iac_openbao" {
  zone_id        = local.keycard_zone_id
  application_id = keycard_application.secrets_platform_iac.id
  resource_id    = keycard_resource.openbao.id
}

locals {
  github_actions_issuer = "https://token.actions.githubusercontent.com"

  # secrets-platform's Tessl organisation, lyman-thorndike. Not the organisation
  # tessl.tf trusts.
  lyman_thorndike_tessl_issuer = "https://api.tessl.io/oidc/01a17f18-007a-7482-9976-5a889bb00fdd"

  # The Tessl environment whose runs may apply config. Set it once the
  # environment exists; until then there's no Tessl workload identity.
  secrets_platform_iac_tessl_environment_id = null
}

# Identifies GitHub Actions jobs. Like Tessl Factory, it can't broker anything.
resource "keycard_provider" "github_actions" {
  zone_id = local.keycard_zone_id
  name    = "GitHub Actions"

  oauth2 = {
    issuer = local.github_actions_issuer
  }
}

resource "keycard_provider" "lyman_thorndike_tessl" {
  zone_id = local.keycard_zone_id
  name    = "Tessl (lyman-thorndike)"

  oauth2 = {
    issuer = local.lyman_thorndike_tessl_issuer
  }
}

# Jobs on secrets-platform's main branch. The job asks GitHub for a token with
# the zone's URL as audience, which is what Keycard expects by default.
resource "keycard_application_workload_identity" "secrets_platform_iac_github" {
  zone_id        = local.keycard_zone_id
  application_id = keycard_application.secrets_platform_iac.id
  provider_id    = keycard_provider.github_actions.id
  # GitHub's immutable subject: owner and repository carry their numeric IDs.
  subject                  = "repo:lyman-thorndike@349020834/secrets-platform@1505721548:ref:refs/heads/main"
  authentication_condition = "claims.repository_owner_id == \"349020834\""
}

# Runs with the IaC environment. TESSL_ID_TOKEN's audience is its issuer.
resource "keycard_application_workload_identity" "secrets_platform_iac_tessl" {
  count = local.secrets_platform_iac_tessl_environment_id == null ? 0 : 1

  zone_id          = local.keycard_zone_id
  application_id   = keycard_application.secrets_platform_iac.id
  provider_id      = keycard_provider.lyman_thorndike_tessl.id
  subject          = "org:01a17f18-007a-7482-9976-5a889bb00fdd:env:${coalesce(local.secrets_platform_iac_tessl_environment_id, "none")}"
  allowed_audience = local.lyman_thorndike_tessl_issuer
}

# Not secret: a client ID only works with a token from its platform.
output "secrets_platform_iac" {
  description = "What secrets-platform's config stage and its CI need: the identifier OpenBao binds as sub (keycard_iac_identifier), and each platform's client ID."
  value = {
    identifier       = keycard_application.secrets_platform_iac.identifier
    github_client_id = keycard_application_workload_identity.secrets_platform_iac_github.client_id
    tessl_client_id  = one(keycard_application_workload_identity.secrets_platform_iac_tessl[*].client_id)
  }
}
