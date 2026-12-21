# The zone's policy set. It leaves out Keycard's managed default-user-grants,
# which permits every user every resource, so users can reach only what a policy
# here permits.

variable "activate_policy_set" {
  description = "Make this the zone's active policy set, replacing the current one."
  type        = bool
  default     = true
}

locals {
  policy_schema_version = "2026-06-18"

  zone_url = "https://${local.keycard_zone_id}.keycard.cloud"

  user_resources = [
    # A `keycard run` session depends on these.
    "${local.zone_url}/policy",
    "${local.zone_url}/events",
    "${local.zone_url}/openid/connect/userinfo",

    keycard_resource.github.identifier,
    keycard_resource.linear.identifier,
  ]

  # Resources that can change or delete data, secrets or shared configuration.
  # Add each new service's admin tier here.
  admin_resources = [
    keycard_resource.cloudflare["admin"].identifier,
    keycard_resource.google["admin"].identifier,
    keycard_resource.openbao.identifier,
  ]

  # Scopes a request may carry besides a tier's own. The Keycard CLI refreshes its
  # session with the standard OIDC scopes, and context.scopes holds those, not the
  # service's. Leaving any of them out of a tier's scope rule denies every CLI
  # request for that tier.
  keycard_session_scopes = ["openid", "email", "profile", "offline_access"]
}

data "keycard_policy" "managed" {
  for_each = toset([
    "default-app-delegation",    # token exchange on behalf of a user
    "default-app-direct-access", # apps acting as themselves, on their dependencies
  ])

  zone_id = local.keycard_zone_id
  name    = each.key
}

resource "keycard_policy" "users" {
  zone_id     = local.keycard_zone_id
  name        = "shortrib-users"
  description = "Admits only shortrib.io users, and lists the resources all of them can reach"
}

resource "keycard_policy_version" "users" {
  zone_id        = local.keycard_zone_id
  policy_id      = keycard_policy.users.id
  schema_version = local.policy_schema_version

  cedar = <<-CEDAR
    @description("Deny users outside shortrib.io everything, whatever else permits them.")
    forbid (
      principal is Keycard::User,
      action,
      resource
    )
    unless { principal.email like "*@shortrib.io" };

    @description("Permit users the resources that everyone in the zone can reach.")
    permit (
      principal is Keycard::User,
      action,
      resource
    )
    when { ${jsonencode(local.user_resources)}.contains(resource.identifier) };
  CEDAR

  lifecycle {
    create_before_destroy = true
  }
}

resource "keycard_policy_set" "zone" {
  zone_id     = local.keycard_zone_id
  name        = "shortrib-zone"
  target_type = "zone"
}

resource "keycard_policy_set_version" "zone" {
  zone_id        = local.keycard_zone_id
  policy_set_id  = keycard_policy_set.zone.id
  schema_version = local.policy_schema_version

  manifest = concat(
    [
      for policy in data.keycard_policy.managed : {
        policy_id         = policy.id
        policy_version_id = policy.latest_version_id
      }
    ],
    [
      for version in [
        keycard_policy_version.users,
        keycard_policy_version.cloudflare,
        keycard_policy_version.google,
        keycard_policy_version.vault,
        keycard_policy_version.tessl_factory,
        ] : {
        policy_id         = version.policy_id
        policy_version_id = version.id
      }
    ],
  )

  lifecycle {
    create_before_destroy = true
  }
}

# Turning activate_policy_set back off does not deactivate the set. To roll back,
# activate default-zone-policies in Keycard Console.
resource "keycard_policy_set_activation" "zone" {
  count = var.activate_policy_set ? 1 : 0

  zone_id               = local.keycard_zone_id
  policy_set_id         = keycard_policy_set.zone.id
  policy_set_version_id = keycard_policy_set_version.zone.id
}
