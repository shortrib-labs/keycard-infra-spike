# The key rotation demo: Tessl Factory runs that rotate position-keeper's leaked
# secrets and write the replacements to OpenBao. In Keycard they're one
# application, Position Keeper Factory. A run exchanges its TESSL_ID_TOKEN with
# the zone for a token addressed to OpenBao, and logs in to OpenBao's keycard
# auth method with it (role secret-rotator, which binds this application's
# identifier as the token's sub).
#
# Its only dependency is OpenBao, so default-app-direct-access lets it reach
# OpenBao acting as itself and nothing else. OpenBao's secret-rotator policy
# then limits it to writing rotation secrets.

locals {
  # lyman-thorndike's secret-rotator environment: secrets-platform's
  # tessl_rotator_environment_id.
  position_keeper_factory_environment_id = "01a28768-76b5-710f-8178-2d5f1d6e581f"
}

resource "keycard_application" "position_keeper_factory" {
  zone_id     = local.keycard_zone_id
  name        = "Position Keeper Factory"
  description = "Tessl Factory runs that rotate position-keeper's leaked secrets in OpenBao"
  identifier  = "urn:shortrib-io:application:position-keeper-factory"
}

resource "keycard_application_dependency" "position_keeper_factory_openbao" {
  zone_id        = local.keycard_zone_id
  application_id = keycard_application.position_keeper_factory.id
  resource_id    = keycard_resource.openbao.id
}

# Runs with the secret-rotator environment. TESSL_ID_TOKEN's audience is its
# issuer, not the zone, so allowed_audience says so.
resource "keycard_application_workload_identity" "position_keeper_factory_tessl" {
  zone_id          = local.keycard_zone_id
  application_id   = keycard_application.position_keeper_factory.id
  provider_id      = keycard_provider.lyman_thorndike_tessl.id
  subject          = "org:01a17f18-007a-7482-9976-5a889bb00fdd:env:${local.position_keeper_factory_environment_id}"
  allowed_audience = local.lyman_thorndike_tessl_issuer
}

# Not secret: the client ID only works with a token from the secret-rotator
# environment.
output "position_keeper_factory" {
  description = "secrets-platform's keycard_rotator_identifier, and the client ID a run sends with its TESSL_ID_TOKEN."
  value = {
    identifier      = keycard_application.position_keeper_factory.identifier
    tessl_client_id = keycard_application_workload_identity.position_keeper_factory_tessl.client_id
  }
}

# position-keeper's GitHub Actions jobs, which read the rotated secrets. Not to
# be confused with Position Keeper Factory, which writes them. A job exchanges
# its GitHub OIDC token (audience: the zone) with keycardai/gha-keycard-auth for
# a token addressed to OpenBao, and logs in to the keycard auth method with it
# (role position-keeper, which binds this application's identifier as the
# token's sub and grants read-position-keeper).
resource "keycard_application" "position_keeper_ci" {
  zone_id     = local.keycard_zone_id
  name        = "Position Keeper CI"
  description = "position-keeper's GitHub Actions jobs, reading their secrets from OpenBao"
  identifier  = "urn:shortrib-io:application:position-keeper-ci"
}

resource "keycard_application_dependency" "position_keeper_ci_openbao" {
  zone_id        = local.keycard_zone_id
  application_id = keycard_application.position_keeper_ci.id
  resource_id    = keycard_resource.openbao.id
}

# Jobs on main, and pull request jobs started by one of the accounts below, so
# CI can test a change before it merges. A pull request job's sub is
# repo:<repo>:pull_request, without the branch, so the subject takes the whole
# repository and the condition narrows it: main by ref, pull requests by
# actor_id, the account whose push or PR action started the run. GitHub gives no
# OIDC token to pull requests from forks.
#
# actor_id stays the original actor when someone else re-runs a job, so a
# re-run by anyone with write access still gets a key if one of these accounts
# started it.
#
# position-keeper uses GitHub's immutable subject format, owner and repository
# with their numeric IDs (`gh api repos/<repo>/actions/oidc/customization/sub`),
# and the condition checks IDs, because they're never reused.
variable "position_keeper_ci_pr_actors" {
  description = "GitHub accounts whose pull requests may fetch position-keeper's secrets: numeric account ID (`gh api users/<login> --jq .id`) to a note saying who it is."
  type        = map(string)
}

resource "keycard_application_workload_identity" "position_keeper_ci_github" {
  zone_id        = local.keycard_zone_id
  application_id = keycard_application.position_keeper_ci.id
  provider_id    = keycard_provider.github_actions.id
  subject        = "repo:lyman-thorndike@349020834/position-keeper@1436271135:*"
  authentication_condition = join(" && ", [
    "claims.repository_owner_id == \"349020834\"",
    "(claims.ref == \"refs/heads/main\" || (claims.event_name == \"pull_request\" && claims.actor_id in ${jsonencode(keys(var.position_keeper_ci_pr_actors))}))",
  ])
}

# Not secret: position-keeper's repository variables KEYCARD_ISSUER and
# KEYCARD_CLIENT_ID, and secrets-platform's consumers.position-keeper.keycard_identifier.
output "position_keeper_ci" {
  description = "position-keeper's repository variables, and secrets-platform's keycard_identifier for it."
  value = {
    identifier       = keycard_application.position_keeper_ci.identifier
    keycard_issuer   = local.zone_url
    github_client_id = keycard_application_workload_identity.position_keeper_ci_github.client_id
  }
}
