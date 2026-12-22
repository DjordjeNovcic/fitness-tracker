# Uključi capability (npr. HEALTHKIT) na App ID-ju preko App Store Connect API-ja.
# Upotreba: ruby ensure-capability.rb KEY_ID ISSUER_ID KEY_PATH BUNDLE_ID CAPABILITY
# Bez gema: JWT (ES256) se potpisuje sa OpenSSL-om iz standardne biblioteke.
require "openssl"
require "json"
require "net/http"
require "base64"
require "uri"

key_id, issuer_id, key_path, bundle_id, capability = ARGV
abort "Upotreba: ensure-capability.rb KEY_ID ISSUER_ID KEY_PATH BUNDLE_ID CAPABILITY" unless capability

def b64url(data)
  Base64.urlsafe_encode64(data, padding: false)
end

key = OpenSSL::PKey::EC.new(File.read(key_path))
now = Time.now.to_i
signing_input = [
  b64url({ alg: "ES256", kid: key_id, typ: "JWT" }.to_json),
  b64url({ iss: issuer_id, iat: now, exp: now + 600, aud: "appstoreconnect-v1" }.to_json)
].join(".")
der = key.sign(OpenSSL::Digest::SHA256.new, signing_input)
raw = OpenSSL::ASN1.decode(der).value.map { |part| part.value.to_s(2).rjust(32, "\x00".b) }.join
TOKEN = "#{signing_input}.#{b64url(raw)}"

def api(method, path, body = nil)
  uri = URI("https://api.appstoreconnect.apple.com#{path}")
  request = (method == :post ? Net::HTTP::Post : Net::HTTP::Get).new(uri)
  request["Authorization"] = "Bearer #{TOKEN}"
  request["Content-Type"] = "application/json"
  request.body = body.to_json if body
  response = Net::HTTP.start(uri.host, uri.port, use_ssl: true) { |http| http.request(request) }
  [response.code.to_i, response.body.to_s.empty? ? {} : JSON.parse(response.body)]
end

status, result = api(:get, "/v1/bundleIds?filter[identifier]=#{URI.encode_www_form_component(bundle_id)}&limit=200")
abort "bundleIds: HTTP #{status} #{result}" unless status == 200
bundle = (result["data"] || []).find { |item| item.dig("attributes", "identifier") == bundle_id }
abort "App ID #{bundle_id} ne postoji (developer.apple.com → Identifiers)." unless bundle

status, result = api(:get, "/v1/bundleIds/#{bundle["id"]}/bundleIdCapabilities")
abort "capabilities: HTTP #{status} #{result}" unless status == 200
if (result["data"] || []).any? { |item| item.dig("attributes", "capabilityType") == capability }
  puts "#{capability} je već uključen za #{bundle_id}."
  exit 0
end

status, result = api(:post, "/v1/bundleIdCapabilities", {
  data: {
    type: "bundleIdCapabilities",
    attributes: { capabilityType: capability },
    relationships: { bundleId: { data: { type: "bundleIds", id: bundle["id"] } } }
  }
})
abort "Uključivanje #{capability}: HTTP #{status} #{result}" unless [200, 201, 409].include?(status)
puts "#{capability} uključen za #{bundle_id}."
