# ==========================================================================================
# Identity (C3): a Cognito user pool, the groups, the frontend's app client and the sign-in pages. Locally Keycloak
# does the same job (apps/dishpatch/keycloak).
#
# What the API checks (apps/dishpatch/api/README.md, "Sign-in settings"): the issuer, RS256 access tokens, the app
# client in `client_id` (a Cognito access token has no `aud`), the groups in `cognito:groups`. Everybody signed in is
# a customer; the groups `staff` and `admin` add the rest. No trigger is needed: unlike Timeledger, the app puts
# nothing of its own into the token.
# ==========================================================================================

locals {
  # The issuer: every token's `iss`, and the base of the discovery document and the keys (JWKS).
  # `endpoint` is the issuer without the scheme: cognito-idp.<region>.amazonaws.com/<pool id>.
  cognito_issuer = "https://${aws_cognito_user_pool.this.endpoint}"

  # The sign-in pages and the token endpoint (/oauth2/token): a second origin, on Cognito's own domain.
  cognito_domain_url = "https://${aws_cognito_user_pool_domain.this.domain}.auth.${var.region}.amazoncognito.com"

  # The browser calls both (discovery and keys at the issuer, tokens at the domain): the CSP's connect-src gets both
  # (frontend.tf). Origins only: no path in a CSP source.
  identity_origins = [
    "https://cognito-idp.${var.region}.amazonaws.com",
    local.cognito_domain_url,
  ]
}

# ---------- The user pool ----------
resource "aws_cognito_user_pool" "this" {
  name = var.project_name # shown in the console

  # Lite: the groups are in the access token without a trigger, and the classic sign-in pages are enough.
  # Essentials (Timeledger's) was needed there for a trigger that writes the ACCESS token; nothing here needs it.
  user_pool_tier = "LITE"

  # A lab: destroy may delete it. Production: ACTIVE, so a wrong apply cannot delete every user.
  deletion_protection = "INACTIVE"

  # People sign in with a user name, case ignored: the demo users and the load generator's customers are
  # customer-1 ... customer-5, staff-bistro, admin, as in the local Keycloak.
  username_configuration {
    case_sensitive = false
  }

  # No sign-up page: the demo users are created by a script (phase D) with their groups. Someone who found the
  # sign-in page cannot make an account.
  admin_create_user_config {
    allow_admin_create_user_only = true
  }

  password_policy {
    minimum_length                   = 12 # length beats character rules
    require_lowercase                = true
    require_uppercase                = true
    require_numbers                  = true
    require_symbols                  = false # the generated passwords are letters and digits (secrets.tf)
    temporary_password_validity_days = 3
  }

  # A second factor with an authenticator app, for whoever turns it on (no SMS: costs money and is weaker).
  mfa_configuration = "OPTIONAL"
  software_token_mfa_configuration {
    enabled = true
  }

  # No e-mail is needed: the users are made by a script, and a forgotten password is set again by an administrator.
  account_recovery_setting {
    recovery_mechanism {
      name     = "admin_only"
      priority = 1
    }
  }
}

# ---------- The groups: the roles the API knows ----------
# A user in no group is a customer. The API ignores any group it does not know.
resource "aws_cognito_user_group" "role" {
  for_each = toset(["staff", "admin"])

  name         = each.key
  user_pool_id = aws_cognito_user_pool.this.id
  description  = each.key == "staff" ? "Staff of a restaurant: the order board" : "Administrators: restaurants, menus, users"
}

# ---------- The sign-in pages ----------
# A random part in the domain: Cognito domains are global, and a rebuilt pool may not get the old one back at once.
resource "random_id" "cognito_domain" {
  byte_length = 4 # 8 hexadecimal characters
}

resource "aws_cognito_user_pool_domain" "this" {
  domain       = "${var.project_name}-${random_id.cognito_domain.hex}" # https://<this>.auth.<region>.amazoncognito.com
  user_pool_id = aws_cognito_user_pool.this.id

  # 1: the classic hosted UI, available on Lite. Its form is plain HTML: the load generator can fill it in.
  managed_login_version = 1
}

# ---------- The frontend's app client ----------
resource "aws_cognito_user_pool_client" "web" {
  name         = "${var.project_name}-web" # Keycloak's dishpatch-web
  user_pool_id = aws_cognito_user_pool.this.id

  # A public client: the code runs in the browser, where a secret cannot be kept. PKCE protects the code instead.
  generate_secret = false

  # The authorization code flow only (no implicit flow: tokens in the URL), on the hosted pages.
  allowed_oauth_flows_user_pool_client = true
  allowed_oauth_flows                  = ["code"]
  allowed_oauth_scopes                 = ["openid", "profile"] # DISHPATCH_AUTH_SCOPE: what the frontend asks for
  supported_identity_providers         = ["COGNITO"]           # the pool's own users, no Google or SAML

  # Where Cognito may send the browser back (apps/dishpatch/frontend/README.md): <address>/signed-in after the
  # sign-in, <address>/ after the sign-out. CloudFront's own address, so the client depends on the distribution.
  callback_urls = ["${local.frontend_url}/signed-in"]
  logout_urls   = ["${local.frontend_url}/"]

  # SRP sends no password over the wire; the refresh token renews the access token in the background.
  explicit_auth_flows = ["ALLOW_USER_SRP_AUTH", "ALLOW_REFRESH_TOKEN_AUTH"]

  # The same lifetimes as Keycloak locally: a 5-minute access token, renewed in the background.
  access_token_validity  = 5
  id_token_validity      = 5
  refresh_token_validity = 600 # 10 hours: a working day, then a new sign-in
  token_validity_units {
    access_token  = "minutes"
    id_token      = "minutes"
    refresh_token = "minutes"
  }

  enable_token_revocation       = true      # sign-out revokes the refresh token (/oauth2/revoke)
  prevent_user_existence_errors = "ENABLED" # a wrong user name and a wrong password get the same answer
}
