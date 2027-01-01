class Rack::Attack
  class Request
    # One IPv6 visitor usually holds a whole /64, so it counts as one client.
    def client
      address = IPAddr.new(ip)
      address.ipv6? ? address.mask(64).to_s : ip
    rescue IPAddr::Error
      ip
    end
  end

  ### Cache ###
  # Uses Rails.cache by default. Overridden per test in RateLimitingTest
  # to an isolated MemoryStore so throttle counts accumulate without
  # affecting other tests.
  #
  # Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new

  ### Health Check Safelist ###
  # Render's health check and any uptime monitor hit /up constantly. Throttle
  # counters are stored in Rails.cache (Solid Cache, so the database), and a
  # database write on every ping would keep the free Neon compute awake around
  # the clock and burn its monthly compute hours. /up returns no data and does
  # no work, so it needs no throttling.
  # A health check has no body, so only bodyless requests skip the rules.
  safelist("health check") do |req|
    req.path == "/up" && req.content_length.to_i.zero?
  end

  ### Body Size ###
  # Our largest real JSON body is a few KB. Thruster limits every other body
  # (MAX_REQUEST_BODY in the Dockerfile).
  MAX_JSON_BYTES = 256.kilobytes

  blocklist("large JSON body") do |req|
    req.content_type.to_s.downcase.include?("json") && req.content_length.to_i > MAX_JSON_BYTES
  end

  # The only blocklist. Another one would need its own response here.
  self.blocklisted_responder = lambda do |_req|
    [ 413, { "Content-Type" => "application/json" }, [ { error: "Request body is too large" }.to_json ] ]
  end

  ### General IP Throttle ###
  # Catches malicious clients or misconfigured scrapers hitting the whole app.
  # 300 requests per 5 minutes is the rack-attack recommended default.
  throttle("req/ip", limit: 300, period: 5.minutes) do |req|
    req.client # unless req.path.start_with?('/assets')
  end

  ### Plan Creation and Sharing Throttles ###
  # Guests can create plans without an account, so one client could otherwise
  # fill the database by dropping its cookie. There is no password sign-in or
  # sign-up form to protect: accounts come from OAuth, throttled below.
  throttle("plans/create/ip", limit: 60, period: 1.hour) do |req|
    req.client if req.post? && req.path.match?(%r{\A/app/planner(\.|\z)})
  end

  throttle("shared/ip", limit: 60, period: 1.minute) do |req|
    req.client if req.path.start_with?("/p/")
  end

  throttle("imports/ip", limit: 20, period: 1.hour) do |req|
    req.client if req.path.start_with?("/app/inventory/import") && !req.get?
  end

  # Quick entry can write a row per material, and a guest can drop the cookie and
  # start over, so guests get a lower limit than accounts.
  throttle("guest-quick-entry/ip", limit: 30, period: 1.hour) do |req|
    req.client if req.path.start_with?("/app/inventory/quick") && !req.get? && req.session["warden.user.user.key"].blank?
  end

  # One material at a time: enough to type in every material by hand, and then some.
  throttle("guest-inventory/ip", limit: 300, period: 1.hour) do |req|
    req.client if req.path.start_with?("/app/inventory/") && !req.get? && req.session["warden.user.user.key"].blank?
  end

  ### OAuth Throttle ###
  # Covers the request and callback phases under /users/auth/. A normal sign-in
  # is two hits (POST to start, GET callback), so 20 a minute is generous.
  throttle("oauth/ip", limit: 20, period: 1.minute) do |req|
    req.client if req.path.downcase.start_with?("/users/auth/")
  end

  ### API Token Throttle ###
  # Scoped to /api/ routes only. Keyed by token so each API consumer
  # gets their own bucket, so one abusive client can't affect others.
  # The token is read with the parser the API controller uses, so every way of
  # writing one key shares one bucket. A header that parser cannot read as a
  # token is keyed as it was sent.
  # The discriminator becomes part of the cache key, and Solid Cache stores keys
  # readably in the database, so key the bucket by the SHA-256 digest (the same
  # form ApiKey stores) and never by the raw token.
  throttle("api/token", limit: 60, period: 1.minute) do |req|
    if req.path.start_with?("/api")
      request = ActionDispatch::Request.new(req.env)
      header = request.authorization
      if header
        token = begin
          ActionController::HttpAuthentication::Token.token_and_options(request)&.first
        rescue ArgumentError # bad bytes, or pairs Rails cannot split
          nil
        end
        Digest::SHA256.hexdigest(token.presence || header)
      end
    end
  end

  ### Throttle Response ###
  # Override default response to return JSON for API routes,
  # plain text for everything else.
  self.throttled_responder = lambda do |req|
    if req.path.start_with?("/api/")
      [ 429, { "Content-Type" => "application/json" },
            [ { error: "Rate limit exceeded. Try again later." }.to_json ] ]
    else
      [ 429, { "Content-Type" => "text/plain" },
            [ "Rate limit exceeded. Try again later." ] ]
    end
  end
end
