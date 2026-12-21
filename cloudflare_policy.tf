# Who may use each Cloudflare tier. Keycard evaluates this when it issues a
# credential, not on each Cloudflare API call.

locals {
  # Keycard user IDs, from `keycard agent api '/zones/{zone}/users'`.
  cloudflare_group_members = {
    deploy = ["9tph3l3zxx86zoh0gg8gbyhsoj"]
    admin  = ["9tph3l3zxx86zoh0gg8gbyhsoj"]
  }

  # Tiers available through the Keycard CLI, whoever is using it. Policy can't
  # tell a person at the terminal from an agent started with `keycard run`, so
  # this is the most that either can get.
  cloudflare_cli_tiers = ["read", "deploy"]
}

resource "keycard_group" "cloudflare" {
  for_each = local.cloudflare_group_members

  zone_id    = local.keycard_zone_id
  name       = "Cloudflare ${each.key}"
  identifier = "cloudflare-${each.key}"
}

resource "keycard_group_member" "cloudflare" {
  for_each = merge([
    for tier, user_ids in local.cloudflare_group_members : {
      for user_id in user_ids : "${tier}/${user_id}" => { tier = tier, user_id = user_id }
    }
  ]...)

  zone_id  = local.keycard_zone_id
  group_id = keycard_group.cloudflare[each.value.tier].id
  user_id  = each.value.user_id
}

resource "keycard_policy" "cloudflare" {
  zone_id     = local.keycard_zone_id
  name        = "cloudflare-tiers"
  description = "Limits who can use each Cloudflare access tier, and with which scopes"
}

resource "keycard_policy_version" "cloudflare" {
  zone_id        = local.keycard_zone_id
  policy_id      = keycard_policy.cloudflare.id
  schema_version = local.policy_schema_version

  cedar = join("\n", concat(
    [
      <<-CEDAR
        @description("Permit all users the read-only Cloudflare tier.")
        permit (
          principal is Keycard::User,
          action,
          resource
        )
        when { resource.identifier == "${keycard_resource.cloudflare["read"].identifier}" };
      CEDAR
    ],
    [
      for tier, group in keycard_group.cloudflare : <<-CEDAR
        @description("Permit members of the ${group.identifier} group the Cloudflare ${tier} tier.")
        permit (
          principal in Keycard::Group::"${group.identifier}",
          action,
          resource
        )
        when { resource.identifier == "${keycard_resource.cloudflare[tier].identifier}" };
      CEDAR
    ],
    [
      for tier in setsubtract(keys(local.cloudflare_tiers), local.cloudflare_cli_tiers) : <<-CEDAR
        @description("Deny the Keycard CLI the Cloudflare ${tier} tier, even for users who are permitted it.")
        forbid (
          principal is Keycard::Application,
          action,
          resource
        )
        when
        {
          principal.identifier == "https://id.keycard.ai/applications/cli/metadata.json" &&
          resource.identifier == "${keycard_resource.cloudflare[tier].identifier}"
        };
      CEDAR
    ],
    [
      for tier, scopes in local.cloudflare_tiers : <<-CEDAR
        @description("Deny requests to the Cloudflare ${tier} tier for scopes outside that tier.")
        forbid (
          principal,
          action,
          resource
        )
        when
        {
          resource.identifier == "${keycard_resource.cloudflare[tier].identifier}" &&
          context has scopes &&
          !(${jsonencode(concat(scopes, local.keycard_session_scopes))}.containsAll(context.scopes))
        };
      CEDAR
    ],
  ))

  lifecycle {
    create_before_destroy = true
  }
}
