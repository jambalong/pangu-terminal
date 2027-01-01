require "test_helper"

class RateLimitingTest < ActionDispatch::IntegrationTest
  setup do
    # Throttles count in fixed windows; start at a window boundary so a burst of
    # requests can never straddle two windows and slip under the limit.
    travel_to Time.utc(2026, 1, 1, 0, 0, 1)
    Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new
    @user = User.create!(email: "ratelimit_#{SecureRandom.hex(4)}@example.com", password: "password123")
    @api_key = @user.api_keys.create!(name: "test key")
    @raw_token = @api_key.raw_token
  end

  teardown do
    travel_back
    Rack::Attack.cache.store = Rails.cache
  end

  test "returns 429 after exceeding API rate limit" do
    61.times do
      get api_v1_inventory_index_path, headers: { "Authorization" => "Bearer #{@raw_token}" }
    end

    assert_response :too_many_requests
    json = JSON.parse(response.body)
    assert_equal "Rate limit exceeded. Try again later.", json["error"]
  end

  test "the API throttle keys its cache entry by a digest, never the raw token" do
    get api_v1_inventory_index_path, headers: { "Authorization" => "Bearer #{@raw_token}" }

    keys = Rack::Attack.cache.store.instance_variable_get(:@data).keys
    api_keys = keys.select { |key| key.include?("api/token") }

    assert_equal 1, api_keys.size
    refute api_keys.any? { |key| key.downcase.include?(@raw_token.downcase) },
      "the raw token must not appear in the cache key (Solid Cache stores keys readably in the database)"
    assert api_keys.first.end_with?(":api/token:#{Digest::SHA256.hexdigest(@raw_token)}")
  end

  test "the API throttle counts each token separately" do
    other_raw_token = @user.api_keys.create!(name: "other key").raw_token

    61.times { get api_v1_inventory_index_path, headers: { "Authorization" => "Bearer #{@raw_token}" } }
    assert_response :too_many_requests

    get api_v1_inventory_index_path, headers: { "Authorization" => "Bearer #{other_raw_token}" }
    assert_response :ok
  end

  test "every header form that signs in with a key shares that key's bucket" do
    forms = api_header_forms(@raw_token)
    forms.each do |header|
      get api_v1_inventory_index_path, headers: { "Authorization" => header }
      assert_response :ok, "#{header.inspect} should sign in"
    end
    (60 - forms.size).times do |i|
      get api_v1_inventory_index_path, headers: { "Authorization" => "Bearer #{@raw_token}, x=#{i}" }
    end
    assert_response :ok

    forms.each do |header|
      get api_v1_inventory_index_path, headers: { "Authorization" => header }
      assert_response :too_many_requests, "#{header.inspect} got its own bucket"
    end

    assert_equal [ Digest::SHA256.hexdigest(@raw_token) ], api_token_discriminators
  end

  test "another key keeps its own bucket whatever the header form" do
    other_raw_token = @user.api_keys.create!(name: "other key").raw_token

    61.times { get api_v1_inventory_index_path, headers: { "Authorization" => "Token token=\"#{@raw_token}\"" } }
    assert_response :too_many_requests

    api_header_forms(other_raw_token).each do |header|
      get api_v1_inventory_index_path, headers: { "Authorization" => header }
      assert_response :ok, "#{header.inspect} should use the other key's bucket"
    end
    assert_equal 2, api_token_discriminators.size
  end

  test "headers Rails cannot read as a token are refused and limited by the header's digest" do
    headers = [
      "", "Bearer", "Basic abc", @raw_token, "bearer #{@raw_token}", "BEARER #{@raw_token}",
      "Bearer #{@raw_token}, =", "Bearer #{@raw_token}\xff", "\xff".b
    ]
    headers.each do |header|
      get api_v1_inventory_index_path, headers: { "Authorization" => header }
      assert_response :unauthorized, "#{header.inspect} should be refused"
    end
    assert_equal headers.map { |header| Digest::SHA256.hexdigest(header) }.sort, api_token_discriminators.sort
    assert api_token_discriminators.none? { |key| key.include?(@raw_token) }

    61.times { get api_v1_inventory_index_path, headers: { "Authorization" => "Bearer #{@raw_token}, =" } }
    assert_response :too_many_requests
  end

  test "bytes that are not text in a token are refused without an error" do
    [ "Bearer \xff".b, "Token token=\"\xc3\x28\"".b, "Bearer #{@raw_token}\x00\x01".b ].each do |header|
      get api_v1_inventory_index_path, headers: { "Authorization" => header }
      assert_response :unauthorized, "#{header.inspect} should be refused"
    end
  end

  test "API requests without a token do not create an api/token counter" do
    get api_v1_inventory_index_path

    assert_response :unauthorized
    keys = Rack::Attack.cache.store.instance_variable_get(:@data).keys
    assert keys.none? { |key| key.include?("api/token") }
  end

  test "guests can save Quick entry 30 times an hour, accounts are not limited by it" do
    31.times { patch inventory_quick_entry_path, params: { quantities: {} } }
    assert_response :too_many_requests

    patch "#{inventory_quick_entry_path}.html", params: { quantities: {} }
    assert_response :too_many_requests
    get inventory_quick_entry_path
    assert_response :ok

    sign_in @user
    get inventory_quick_entry_path # the session now holds the account
    patch inventory_quick_entry_path, params: { quantities: {} }
    assert_not_equal 429, response.status
  end

  test "guests can save single materials 300 times an hour, accounts are not limited by it" do
    save = -> { patch inventory_item_path("shell_credit"), params: { inventory_item: { quantity: 1 } } }
    150.times { save.call }
    travel 6.minutes # past the general limit's window, still in the same hour
    150.times { save.call }
    assert_response :redirect
    travel 6.minutes
    save.call
    assert_response :too_many_requests

    sign_in @user
    get inventory_items_path # the session now holds the account
    save.call
    assert_response :redirect
  end

  test "a guest logging runs counts toward the 300 inventory saves an hour" do
    save = -> { post inventory_runs_path, params: {} }
    150.times { save.call }
    travel 6.minutes # past the general limit's window, still in the same hour
    150.times { save.call }
    assert_response :not_found
    travel 6.minutes
    save.call
    assert_response :too_many_requests
  end

  test "returns 429 after exceeding the OAuth throttle" do
    21.times { get "/users/auth/unknown" }

    assert_response :too_many_requests
  end

  test "returns 429 after too many plan creations from one IP" do
    61.times { post "/app/planner", params: {} }

    assert_response :too_many_requests
  end

  test "health checks are never throttled or counted" do
    301.times { get rails_health_check_path }

    assert_response :ok
    assert_equal 0, Rack::Attack.cache.store.instance_variable_get(:@data).size,
      "/up must not write throttle counters (they live in the database in production)"
  end

  test "returns 429 after too many inventory imports from one IP" do
    21.times { post "/app/inventory/import", params: {} }

    assert_response :too_many_requests
  end

  test "returns 429 after too many shared-plan page requests from one IP" do
    61.times { get "/p/#{'a' * 22}" }

    assert_response :too_many_requests
  end

  test "every way of writing the plan creation address counts toward its limit" do
    paths = %w[ /app/planner /app/planner.html /app/planner.turbo_stream /app//planner/ ]
    61.times { |n| post paths[n % paths.size], params: {} }

    assert_response :too_many_requests
  end

  test "the plan creation limit does not count other posts under the planner" do
    post "/app/planner/1/share"

    assert throttle_keys.none? { |key| key.include?("plans/create/ip") }
  end

  test "the OAuth limit ignores case, as OmniAuth does" do
    21.times { post "/Users/Auth/discord" }

    assert_response :too_many_requests
  end

  test "IPv6 addresses in one /64 share a limit, others do not" do
    visit = ->(ip) { get "/p/#{'a' * 22}", headers: { "REMOTE_ADDR" => ip } }
    61.times { |n| visit.call("2001:db8:1:1::#{n.to_s(16)}") }
    assert_response :too_many_requests

    visit.call("2001:db8:1:2::1")
    assert_response :not_found
    visit.call("203.0.113.9")
    assert_response :not_found
  end

  test "a large JSON body is refused before it is read, on every route" do
    body = { name: "a" * 300.kilobytes }.to_json
    [ "/api/v1/profile", "/app/planner" ].each do |path|
      post path, params: body, headers: { "CONTENT_TYPE" => "application/json" }
      assert_response :content_too_large
    end

    get "/up", env: { "RAW_POST_DATA" => body, "CONTENT_TYPE" => "application/json", "CONTENT_LENGTH" => body.bytesize.to_s }
    assert_response :content_too_large
  end

  test "a 1 MB pasted import is not refused for its size" do
    post inventory_import_path, params: { data: "key,quantity\nshell_credit,5\n".ljust(1.megabyte) }

    assert_response :success
  end

  private

  def throttle_keys = Rack::Attack.cache.store.instance_variable_get(:@data).keys

  # Ways of writing one key that the API controller accepts.
  def api_header_forms(token)
    [
      "Bearer #{token}", "Bearer    #{token}", "Bearer\t#{token}", "Bearer #{token}   ",
      "Token #{token}", "Token token=#{token}", "Token token=\"#{token}\"", "Bearer token=\"#{token}\"",
      "Bearer \"#{token}\"", "Bearer #{token}, x=1", "Bearer #{token},x=2", "Bearer #{token}; x=1",
      "Bearer #{token}\tx=1", "Bearer , #{token}", "Bearer #{token}".b
    ]
  end

  def api_token_discriminators
    throttle_keys.filter_map { |key| key[/:api\/token:(.*)\z/m, 1] }
  end
end
