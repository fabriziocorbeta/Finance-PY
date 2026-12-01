require "net/http"
require "openssl"
require "base64"
require "json"
require "jwt"

# Pure-Ruby RFC 8291 (aes128gcm) + RFC 8292 (VAPID) Web Push sender.
# Uses OpenSSL and the already-installed `jwt` gem so no extra gems are required.
class WebPushSender
  def initialize(subscription)
    @subscription = subscription
  end

  def send_notification(title:, body:, url: "/", tag: nil)
    payload = JSON.generate({ title: title, body: body, url: url, tag: tag }.compact)
    uri = URI.parse(@subscription.endpoint)
    encrypted = encrypt_payload(payload)
    vapid_headers = build_vapid_headers(uri)

    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = uri.scheme == "https"
    http.open_timeout = 5
    http.read_timeout = 10

    request = Net::HTTP::Post.new(uri.request_uri)
    request["Content-Type"] = "application/octet-stream"
    request["Content-Encoding"] = "aes128gcm"
    request["TTL"] = "86400"
    request["Authorization"] = vapid_headers[:authorization]
    request.body = encrypted

    response = http.request(request)

    if response.code == "404" || response.code == "410"
      @subscription.destroy
      return false
    end

    response.is_a?(Net::HTTPSuccess)
  rescue StandardError => e
    Rails.logger.warn("WebPushSender failed for subscription #{@subscription.id}: #{e.class} - #{e.message}")
    false
  end

  private

    def build_vapid_headers(uri)
      keys = Setting.vapid_keys
      audience = "#{uri.scheme}://#{uri.host}#{uri.port && ![ 80, 443 ].include?(uri.port) ? ":#{uri.port}" : ""}"
      subject = ENV.fetch("VAPID_SUBJECT", "mailto:admin@financespy.local")

      claims = {
        aud: audience,
        exp: 12.hours.from_now.to_i,
        sub: subject
      }

      ec_key = ec_key_from_vapid(keys[:public_key], keys[:private_key])
      token = JWT.encode(claims, ec_key, "ES256", { typ: "JWT" })

      {
        authorization: "vapid t=#{token}, k=#{keys[:public_key]}"
      }
    end

    def ec_key_from_vapid(pub_b64, priv_b64)
      pub_bytes = Base64.urlsafe_decode64(pub_b64)
      priv_bytes = Base64.urlsafe_decode64(priv_b64)

      group = OpenSSL::PKey::EC::Group.new("prime256v1")
      bn_pub = OpenSSL::BN.new(pub_bytes, 2)
      bn_priv = OpenSSL::BN.new(priv_bytes, 2)
      pub_point = OpenSSL::PKey::EC::Point.new(group, bn_pub)

      asn1 = OpenSSL::ASN1::Sequence([
        OpenSSL::ASN1::Integer.new(1),
        OpenSSL::ASN1::OctetString.new(priv_bytes.rjust(32, "\x00")),
        OpenSSL::ASN1::ObjectId.new("prime256v1", 0, :EXPLICIT),
        OpenSSL::ASN1::BitString.new(pub_point.to_octet_string(:uncompressed), 1, :EXPLICIT)
      ])

      OpenSSL::PKey::EC.new(asn1.to_der)
    end

    # RFC 8291 aes128gcm encryption
    def encrypt_payload(plaintext)
      client_public_bytes = Base64.urlsafe_decode64(@subscription.p256dh)
      auth_secret = Base64.urlsafe_decode64(@subscription.auth)

      server_ec = OpenSSL::PKey::EC.generate("prime256v1")
      server_public_bytes = server_ec.public_key.to_octet_string(:uncompressed)

      group = OpenSSL::PKey::EC::Group.new("prime256v1")
      client_point = OpenSSL::PKey::EC::Point.new(group, OpenSSL::BN.new(client_public_bytes, 2))
      shared_secret = server_ec.dh_compute_key(client_point)

      salt = OpenSSL::Random.random_bytes(16)

      # IKM = HKDF-Extract(auth_secret, shared_secret) -> HKDF-Expand(PRK, "WebPush: info\x00" + client_pub + server_pub, 32)
      prk_key = OpenSSL::HMAC.digest("SHA256", auth_secret, shared_secret)
      key_info = "WebPush: info\x00".b + client_public_bytes.b + server_public_bytes.b
      ikm = hkdf_expand(prk_key, key_info, 32)

      prk = OpenSSL::HMAC.digest("SHA256", salt, ikm)
      cek = hkdf_expand(prk, "Content-Encoding: aes128gcm\x00".b, 16)
      nonce = hkdf_expand(prk, "Content-Encoding: nonce\x00".b, 12)

      cipher = OpenSSL::Cipher.new("aes-128-gcm")
      cipher.encrypt
      cipher.key = cek
      cipher.iv = nonce

      padded = plaintext.b + "\x02".b
      ciphertext = cipher.update(padded) + cipher.final + cipher.auth_tag

      # aes128gcm header: salt (16) || rs (4, big-endian) || idlen (1) || keyid (65)
      rs = [ 4096 ].pack("N")
      idlen = [ server_public_bytes.bytesize ].pack("C")
      salt + rs + idlen + server_public_bytes + ciphertext
    end

    def hkdf_expand(prk, info, length)
      t = "".b
      okm = "".b
      counter = 1
      while okm.bytesize < length
        t = OpenSSL::HMAC.digest("SHA256", prk, t + info + [ counter ].pack("C"))
        okm << t
        counter += 1
      end
      okm.byteslice(0, length)
    end
end
