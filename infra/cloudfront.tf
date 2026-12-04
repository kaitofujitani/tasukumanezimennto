# CloudFront：EC2 の前に置いて、HTTPS で開けるようにする（docs/infra.md・段階4）
# ブラウザ ─(HTTPS)→ CloudFront ─(HTTP 8080)→ EC2。https://〈ランダムな名前〉.cloudfront.net で開く。
# 証明書は CloudFront のものをそのまま使う（独自ドメインは使わない）。
# 料金：毎月の無料枠（転送 1TB・リクエスト 1,000万回・Function 200万回）の中に収まる

# 家の IP（var.allowed_cidr）以外からの通信を断る小さなプログラム。リクエストが来るたびに、EC2 に送る前に動く。
# CloudFront から EC2 への通信は CloudFront の IP から届くので、セキュリティグループでは家の IP を見分けられない。そのためここで断る
resource "aws_cloudfront_function" "allow_my_ip" {
  name    = "${var.project}-allow-my-ip"
  runtime = "cloudfront-js-2.0"
  comment = "Allow only var.allowed_cidr"
  publish = true

  code = <<-EOT
    var ALLOWED = "${var.allowed_cidr}";

    // "203.0.113.5" を 32 ビットの数にする（IPv6 は -1）
    function toInt(ip) {
      var p = ip.split(".");
      if (p.length !== 4) return -1;
      return ((parseInt(p[0], 10) << 24) >>> 0) + (parseInt(p[1], 10) << 16) + (parseInt(p[2], 10) << 8) + parseInt(p[3], 10);
    }

    function handler(event) {
      var parts = ALLOWED.split("/");
      var bits = parseInt(parts[1], 10);
      var mask = bits === 0 ? 0 : (~0 << (32 - bits)) >>> 0;
      var ip = toInt(event.viewer.ip);
      if (ip >= 0 && ((ip & mask) >>> 0) === ((toInt(parts[0]) & mask) >>> 0)) {
        return event.request;
      }
      return {
        statusCode: 403,
        statusDescription: "Forbidden",
        headers: { "content-type": { value: "text/plain; charset=utf-8" } },
        body: { encoding: "text", data: "Forbidden" }
      };
    }
  EOT
}

# AWS が用意している設定：キャッシュしない（画面も API もログインが必要で、毎回 EC2 に聞く）
data "aws_cloudfront_cache_policy" "disabled" {
  name = "Managed-CachingDisabled"
}

# AWS が用意している設定：ブラウザから来たヘッダー・Cookie・クエリを、Host 以外すべて EC2 に送る（ログインの Cookie を通すため）。
# CloudFront が付けるヘッダー（CloudFront-Forwarded-Proto など）も送る。アプリはこれを見て HTTPS で来たと判断する（start-app.sh）
data "aws_cloudfront_origin_request_policy" "all_viewer" {
  name = "Managed-AllViewerExceptHostHeader"
}

resource "aws_cloudfront_distribution" "app" {
  enabled         = true
  comment         = "${var.project} (HTTPS in front of EC2)"
  is_ipv6_enabled = false            # IPv6 で来ると家の IP（IPv4）と比べられないので、IPv4 だけで受ける
  price_class     = "PriceClass_200" # 日本を含む地域の拠点だけを使う

  origin {
    # EC2 の公開 DNS 名。EC2 を止めて起動し直すと変わるので、そのときは terraform apply で更新する
    domain_name = aws_instance.app.public_dns
    origin_id   = "ec2"

    custom_origin_config {
      http_port              = 8080
      https_port             = 443
      origin_protocol_policy = "http-only" # CloudFront → EC2 は AWS の中の通信。EC2 に証明書はないので HTTP で送る
      origin_ssl_protocols   = ["TLSv1.2"]
    }
  }

  default_cache_behavior {
    target_origin_id         = "ec2"
    viewer_protocol_policy   = "redirect-to-https" # http:// で来たら https:// に移す
    allowed_methods          = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
    cached_methods           = ["GET", "HEAD"]
    cache_policy_id          = data.aws_cloudfront_cache_policy.disabled.id
    origin_request_policy_id = data.aws_cloudfront_origin_request_policy.all_viewer.id
    compress                 = true

    function_association {
      event_type   = "viewer-request"
      function_arn = aws_cloudfront_function.allow_my_ip.arn
    }
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    cloudfront_default_certificate = true # *.cloudfront.net の証明書
  }

  tags = {
    Name = "${var.project}-app"
  }
}
