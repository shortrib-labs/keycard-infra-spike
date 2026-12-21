# Who may use each Google Cloud tier. Keycard evaluates this when it issues a
# credential, not on each Google API call, and Google still checks IAM.
#
# Unlike Cloudflare, the Keycard CLI may use the admin tier, so that projects can
# be bootstrapped through `keycard run`. Policy can't tell a person at the
# terminal from an agent started with `keycard run`, so an agent started by an
# admin gets admin too. Only google-admin members are permitted it.

locals {
  # Keycard user IDs, from `keycard agent api '/zones/{zone}/users'`.
  google_group_members = {
    deploy = ["9tph3l3zxx86zoh0gg8gbyhsoj"]
    admin  = ["9tph3l3zxx86zoh0gg8gbyhsoj"]
  }
}

resource "keycard_group" "google" {
  for_each = local.google_group_members

  zone_id    = local.keycard_zone_id
  name       = "Google ${each.key}"
  identifier = "google-${each.key}"
}

resource "keycard_group_member" "google" {
  for_each = merge([
    for tier, user_ids in local.google_group_members : {
      for user_id in user_ids : "${tier}/${user_id}" => { tier = tier, user_id = user_id }
    }
  ]...)

  zone_id  = local.keycard_zone_id
  group_id = keycard_group.google[each.value.tier].id
  user_id  = each.value.user_id
}

resource "keycard_policy" "google" {
  zone_id     = local.keycard_zone_id
  name        = "google-tiers"
  description = "Limits who can use each Google Cloud access tier, and with which scopes"
}

resource "keycard_policy_version" "google" {
  zone_id        = local.keycard_zone_id
  policy_id      = keycard_policy.google.id
  schema_version = local.policy_schema_version

  cedar = join("\n", concat(
    [
      <<-CEDAR
        @description("Permit all users the read-only Google Cloud tier.")
        permit (
          principal is Keycard::User,
          action,
          resource
        )
        when { resource.identifier == "${keycard_resource.google["read"].identifier}" };
      CEDAR
    ],
    [
      for tier, group in keycard_group.google : <<-CEDAR
        @description("Permit members of the ${group.identifier} group the Google Cloud ${tier} tier.")
        permit (
          principal in Keycard::Group::"${group.identifier}",
          action,
          resource
        )
        when { resource.identifier == "${keycard_resource.google[tier].identifier}" };
      CEDAR
    ],
    [
      for tier, tier_resource in keycard_resource.google : <<-CEDAR
        @description("Deny requests to the Google Cloud ${tier} tier for scopes outside that tier.")
        forbid (
          principal,
          action,
          resource
        )
        when
        {
          resource.identifier == "${tier_resource.identifier}" &&
          context has scopes &&
          !(${jsonencode(concat(tier_resource.oauth2.scopes, local.keycard_session_scopes))}.containsAll(context.scopes))
        };
      CEDAR
    ],
  ))

  lifecycle {
    create_before_destroy = true
  }
}
