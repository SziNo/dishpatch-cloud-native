# ==========================================================================================
# The frontend (C3): the built Vue app (static files) in a private S3 bucket, served by CloudFront, and /api/* sent to
# the platform's Gateway through a VPC origin (api.tf). One address for both, so the browser calls its own origin.
# Nobody reaches the bucket directly: only this CloudFront distribution may read it (OAC).
# The address is CloudFront's own: https://<id>.cloudfront.net (no domain of our own, no certificate to manage).
# No config.json: the app asks GET /api/config who the identity provider is (apps/dishpatch/frontend/README.md).
# ==========================================================================================

data "aws_caller_identity" "current" {} # this account's id: only for the bucket's unique name

locals {
  # The app's address: CloudFront's own domain. Cognito's app client sends the browser back here (identity.tf).
  frontend_url = "https://${aws_cloudfront_distribution.frontend.domain_name}"
}

# ---------- The bucket ----------
# Bucket names are global across all AWS accounts: the account ID and the region make it unique.
resource "aws_s3_bucket" "frontend" {
  bucket = "${var.project_name}-frontend-${data.aws_caller_identity.current.account_id}-${var.region}"

  # A lab: the files are only a build output (CI uploads them again), so destroy may empty the bucket.
  force_destroy = true
}

# All four switches on: no public ACL, no public bucket policy, whatever is written later.
resource "aws_s3_bucket_public_access_block" "frontend" {
  bucket = aws_s3_bucket.frontend.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# ACLs off: only the bucket policy decides who may read (the default for new buckets, written out).
resource "aws_s3_bucket_ownership_controls" "frontend" {
  bucket = aws_s3_bucket.frontend.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

# Encrypted with S3's own key (SSE-S3): free, and CloudFront can read it through OAC without a KMS key policy.
resource "aws_s3_bucket_server_side_encryption_configuration" "frontend" {
  bucket = aws_s3_bucket.frontend.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# ---------- Who may read it: only our distribution ----------
# Origin Access Control: CloudFront signs every request to S3 (SigV4), S3 checks the signature.
resource "aws_cloudfront_origin_access_control" "frontend" {
  name                              = "${var.project_name}-frontend"
  description                       = "CloudFront reads the frontend bucket"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

data "aws_iam_policy_document" "frontend_bucket" {
  statement {
    sid       = "CloudFrontReadsTheFiles"
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.frontend.arn}/*"]

    principals {
      type        = "Service"
      identifiers = ["cloudfront.amazonaws.com"]
    }

    # Not any CloudFront distribution of any account: only this one.
    condition {
      test     = "StringEquals"
      variable = "AWS:SourceArn"
      values   = [aws_cloudfront_distribution.frontend.arn]
    }
  }
}

resource "aws_s3_bucket_policy" "frontend" {
  bucket = aws_s3_bucket.frontend.id
  policy = data.aws_iam_policy_document.frontend_bucket.json

  # The public access block first: with it, a policy that made the bucket public would be refused.
  depends_on = [aws_s3_bucket_public_access_block.frontend]
}

# ---------- The SPA routes ----------
resource "aws_cloudfront_function" "spa_routing" {
  name    = "${var.project_name}-spa-routing"
  runtime = "cloudfront-js-2.0"
  comment = "Vue routes without a file (/orders) get index.html"
  publish = true
  code    = file("${path.module}/functions/spa-routing.js")
}

# ---------- The Content-Security-Policy: from the app's own file ----------
# apps/dishpatch/frontend/vite.config.ts holds the policy the browser check runs under ("npm run preview" sends it).
# It is read from there, so the app and CloudFront cannot drift apart; only connect-src changes: the local Keycloak
# becomes Cognito's two origins (identity.tf). A directive is a quoted string like "script-src 'self'".
locals {
  vite_config = file("${path.module}/../../apps/dishpatch/frontend/vite.config.ts")

  csp_from_app  = [for match in regexall("\"([a-z-]+-(?:src|uri|action|ancestors) [^\"]+)\"", local.vite_config) : match[0]]
  csp_local_idp = "http://localhost:8180" # the local Keycloak in the app's file

  content_security_policy = join("; ", [
    for directive in local.csp_from_app : replace(directive, local.csp_local_idp, join(" ", local.identity_origins))
  ])
}

resource "aws_cloudfront_response_headers_policy" "security" {
  name    = "${var.project_name}-security-headers"
  comment = "CSP from apps/dishpatch/frontend/vite.config.ts, HSTS, nosniff, no referrer"

  security_headers_config {
    # What the browser may load and from where: the most important XSS defence.
    content_security_policy {
      content_security_policy = local.content_security_policy
      override                = true # replaces the header if the origin (the API) sent one
    }

    # HTTPS only, for a year. No preload: decided when the app has its own domain.
    strict_transport_security {
      access_control_max_age_sec = 31536000
      include_subdomains         = false # cloudfront.net is not ours
      preload                    = false
      override                   = true
    }

    # The browser must not guess a file's type: a text file is never run as a script.
    content_type_options {
      override = true
    }

    # Other sites learn nothing in the Referer header (an order's page has its id in the path).
    referrer_policy {
      referrer_policy = "no-referrer"
      override        = true
    }
  }

  lifecycle {
    # Stop on anything not understood rather than serve a weaker policy.
    precondition {
      condition     = length(local.csp_from_app) == 8
      error_message = "Not 8 CSP directives found in apps/dishpatch/frontend/vite.config.ts: its form changed, change frontend.tf with it."
    }
    precondition {
      condition     = strcontains(local.vite_config, local.csp_local_idp) && !strcontains(local.content_security_policy, "localhost")
      error_message = "The local identity provider in vite.config.ts is not http://localhost:8180 any more: connect-src would not get Cognito."
    }
  }
}

resource "aws_cloudfront_distribution" "frontend" {
  enabled = true
  # The name shown in the console's list of distributions.
  comment = "${var.project_name}: frontend (S3) and API (Gateway)"
  # What https://<id>.cloudfront.net/ (no path) returns.
  default_root_object = "index.html"
  # Edge locations in Europe and North America only: the cheapest price class.
  price_class = "PriceClass_100"
  # HTTP/2 and HTTP/3 (QUIC) to the browsers, and IPv6, at no extra cost.
  http_version    = "http2and3"
  is_ipv6_enabled = true

  # No access logs, on purpose: the live connection's query string holds an access token (/api/hubs/live?access_token=),
  # and CloudFront's standard logs keep query strings (before-the-platform.md: "must not store the query").

  # ---------- Where the files come from: the bucket ----------
  origin {
    origin_id                = "frontend-s3"
    domain_name              = aws_s3_bucket.frontend.bucket_regional_domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.frontend.id # signed requests (the OAC above)
  }

  # ---------- The second origin: the platform's Gateway through the VPC origin (api.tf) ----------
  origin {
    origin_id   = "gateway-nlb"
    domain_name = data.aws_lb.gateway.dns_name # private, but CloudFront resolves it inside the VPC

    vpc_origin_config {
      vpc_origin_id = aws_cloudfront_vpc_origin.gateway.id
    }
  }

  # ---------- Every path but /api/*: the files ----------
  default_cache_behavior {
    target_origin_id       = "frontend-s3"
    viewer_protocol_policy = "redirect-to-https" # http:// gets a 301 to https://
    allowed_methods        = ["GET", "HEAD"]     # static files take no POST
    cached_methods         = ["GET", "HEAD"]
    compress               = true # gzip / brotli: smaller JS and CSS

    # The names under /assets/ hold a hash, so they may stay cached; index.html is uploaded with no-cache (phase D).
    cache_policy_id            = data.aws_cloudfront_cache_policy.caching_optimized.id
    response_headers_policy_id = aws_cloudfront_response_headers_policy.security.id

    # Runs before the cache is even checked: /orders becomes /index.html (functions/spa-routing.js).
    function_association {
      event_type   = "viewer-request"
      function_arn = aws_cloudfront_function.spa_routing.arn
    }
  }

  # ---------- /api/*: the backend (REST, and the live connection's WebSocket on /api/hubs/*) ----------
  # The management ports (8081: /healthz, /readyz, /metrics) stay inside the cluster: the Gateway routes 8080 only.
  ordered_cache_behavior {
    path_pattern     = "/api/*"
    target_origin_id = "gateway-nlb"
    # https-only, not redirect-to-https: a 301 for a POST would make the browser send it again as a GET.
    viewer_protocol_policy = "https-only"
    allowed_methods        = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
    cached_methods         = ["GET", "HEAD"]
    compress               = true

    cache_policy_id            = data.aws_cloudfront_cache_policy.caching_disabled.id    # nothing cached (api.tf)
    origin_request_policy_id   = data.aws_cloudfront_origin_request_policy.all_viewer.id # the whole request (api.tf)
    response_headers_policy_id = aws_cloudfront_response_headers_policy.security.id
  }

  restrictions {
    geo_restriction {
      restriction_type = "none" # a required block: no country is blocked
    }
  }

  # CloudFront's own certificate for *.cloudfront.net: no domain, no ACM certificate.
  viewer_certificate {
    cloudfront_default_certificate = true
  }
}

# AWS's managed cache policy for static files, looked up by name.
data "aws_cloudfront_cache_policy" "caching_optimized" {
  name = "Managed-CachingOptimized"
}
