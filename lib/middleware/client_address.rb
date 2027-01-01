require "ipaddr"

# Production only. Every public request reaches Render through Cloudflare, which puts
# the visitor's address in CF-Connecting-IP. REMOTE_ADDR becomes that one address, for
# Rack::Attack, Rails and the log, and the other address headers are dropped.
class ClientAddress
  def initialize(app)
    @app = app
  end

  def call(env)
    env.delete("HTTP_FORWARDED")
    env.delete("HTTP_CLIENT_IP")
    # Without the Cloudflare header (health checks, internal calls), fall back to the
    # last public address in X-Forwarded-For, then to the connection.
    address = parse(env["HTTP_CF_CONNECTING_IP"]) || parse(Rack::Request.new(env).ip)
    env.delete("HTTP_X_FORWARDED_FOR")
    env["REMOTE_ADDR"] = address if address

    @app.call(env)
  end

  private

  # Exactly one address. IPAddr alone would also take a range such as "1.2.3.4/8".
  def parse(value)
    IPAddr.new(value).native.to_s if value&.match?(/\A[\h.:]+\z/)
  rescue IPAddr::Error
    nil
  end
end
