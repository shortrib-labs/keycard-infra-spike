# Lets Keycard broker Google OAuth access tokens, so the Terraform google provider
# and other tools can run with a GOOGLE_OAUTH_ACCESS_TOKEN from `keycard run`.
#
# The Google OAuth client was made by hand in Google Cloud Console, and the
# provider was created in Keycard Console on 2026-08-31. Its client ID and secret
# work, so Terraform leaves them alone (see ignore_changes below).
#
# Google is real OIDC, so the issuer is enough: Keycard finds the endpoints by
# discovery, and Keycard Console's "Test connection" should pass.
#
# Consent screen: the OAuth app is Internal to the shortrib.io Google Workspace,
# so only shortrib.io accounts can consent, sensitive scopes like cloud-platform
# need no verification, and refresh tokens don't expire after 7 days as they do
# for External apps in Testing mode. Scopes needn't be declared under Data
# Access; to declare them, use "Manually add scopes", because the list shows only
# APIs enabled in the client's project.
#
# Tools: the Terraform google provider reads GOOGLE_OAUTH_ACCESS_TOKEN. gcloud
# reads a token only from a file (CLOUDSDK_AUTH_ACCESS_TOKEN_FILE), and the client
# libraries use Application Default Credentials, so both need a wrapper.

# Once imported, this block can be removed.
import {
  to = keycard_provider.google
  id = "zones/${local.keycard_zone_id}/providers/enqw0oquopmn1owkir0fqbkqxi"
}

resource "keycard_provider" "google" {
  zone_id = local.keycard_zone_id
  name    = "Google"

  oauth2 = {
    issuer = "https://accounts.google.com"
  }

  lifecycle {
    # Set in Keycard Console, not here. Keycard never returns the secret, so
    # without this every plan would try to clear both. To manage them here
    # instead, add variables like github.tf's and remove this.
    ignore_changes = [client_id, client_secret]
  }
}

# Google's OAuth scopes are broad: they limit which kinds of API a token can call,
# and IAM decides which resources. A token can do what both its scopes and the
# user's IAM roles allow. As with Cloudflare, keycard.toml names a resource but
# not scopes, so each tier is its own resource. google_policy.tf decides who may
# use which.
locals {
  google_scope_prefix = "https://www.googleapis.com/auth/"

  google_tiers = {
    # Reads everything: enough for `terraform plan`.
    read = ["cloud-platform.read-only"]

    # Changes Compute Engine (instances, disks, networks, firewalls, addresses)
    # and reads everything else: enough for day-to-day applies. devstorage.read_write
    # is for Terraform state in Cloud Storage, which every plan and apply writes
    # (state and its lock); IAM still decides which buckets.
    deploy = ["compute", "devstorage.read_write", "cloud-platform.read-only"]

    # Everything, including enabling APIs, IAM and billing: needed to bootstrap
    # a project.
    admin = ["cloud-platform"]
  }
}

resource "keycard_resource" "google" {
  for_each = local.google_tiers

  zone_id                = local.keycard_zone_id
  name                   = "Google Cloud (${each.key})"
  identifier             = "urn:shortrib-io:resource:google:${each.key}"
  credential_provider_id = keycard_provider.google.id

  oauth2 = {
    scopes = [for scope in each.value : "${local.google_scope_prefix}${scope}"]
  }
}
