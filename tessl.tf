# Verifies identity tokens issued by Tessl Factory. The issuer publishes signing
# keys but no authorization or token endpoint, so this provider can identify
# workloads but can't broker credentials, and needs no client ID or secret.
variable "tessl_factory_issuer" {
  description = "Issuer of the Tessl Factory identity tokens this zone trusts: https://api.tessl.io/oidc/<organisation id>."
  type        = string
}

resource "keycard_provider" "tessl_factory" {
  zone_id = local.keycard_zone_id
  name    = "Tessl Factory"

  oauth2 = {
    issuer = var.tessl_factory_issuer
  }
}

locals {
  tessl_factory_resources = [
    for tier in ["read", "deploy"] : keycard_resource.cloudflare[tier].identifier
  ]
}

resource "keycard_policy" "tessl_factory" {
  zone_id     = local.keycard_zone_id
  name        = "tessl-factory"
  description = "Limits what workloads identified by Tessl Factory can reach"
}

resource "keycard_policy_version" "tessl_factory" {
  zone_id        = local.keycard_zone_id
  policy_id      = keycard_policy.tessl_factory.id
  schema_version = local.policy_schema_version

  # The permit covers a workload acting as itself, with no user behind it. The
  # forbid leaves the principal open so that it also covers delegated requests,
  # which are checked once for the user and once for the application.
  cedar = <<-CEDAR
    @description("Permit any identity issued by Tessl Factory, acting as itself, to read and deploy.")
    permit (
      principal is Keycard::Application,
      action,
      resource
    )
    when
    {
      ${jsonencode(local.tessl_factory_resources)}.contains(resource.identifier) &&
      context.on_behalf == false &&
      context.impersonate == false &&
      context has actor_claims &&
      context.actor_claims has issuer_claims &&
      context.actor_claims.issuer_claims.contains({"key": "iss", "value": "${keycard_provider.tessl_factory.oauth2.issuer}"})
    };

    @description("Deny admin resources to any identity issued by Tessl Factory, including one acting for a user.")
    forbid (
      principal,
      action,
      resource
    )
    when
    {
      ${jsonencode(local.admin_resources)}.contains(resource.identifier) &&
      context has actor_claims &&
      context.actor_claims has issuer_claims &&
      context.actor_claims.issuer_claims.contains({"key": "iss", "value": "${keycard_provider.tessl_factory.oauth2.issuer}"})
    };
  CEDAR

  lifecycle {
    create_before_destroy = true
  }
}
