require "test_helper"
require Rails.root.join("lib/middleware/client_address")

# Installed in production only (config/environments/production.rb).
class ClientAddressTest < ActiveSupport::TestCase
  def seen(headers)
    env = Rack::MockRequest.env_for("/", { "REMOTE_ADDR" => "127.0.0.1" }.merge(headers))
    ClientAddress.new(->(inner) { [ 200, inner, [] ] }).call(env)[1]
  end

  def address(headers) = seen(headers)["REMOTE_ADDR"]

  test "the address Cloudflare reports wins over anything else" do
    assert_equal "203.0.113.9", address("HTTP_CF_CONNECTING_IP" => "203.0.113.9",
      "HTTP_X_FORWARDED_FOR" => "198.51.100.1, 172.70.0.9, 10.0.0.1")
    assert_equal "2001:db8::1", address("HTTP_CF_CONNECTING_IP" => "2001:DB8:0::1")
    assert_equal "203.0.113.9", address("HTTP_CF_CONNECTING_IP" => "::ffff:203.0.113.9")
  end

  test "without a usable Cloudflare address the last public forwarded address is used" do
    [ nil, "", "abc", "1.2.3.4, 5.6.7.8", "1.2.3.4/8", "999.1.1.1", "1.2.3.4\n5.6.7.8" ].each do |bad|
      assert_equal "198.51.100.2", address({ "HTTP_CF_CONNECTING_IP" => bad,
        "HTTP_X_FORWARDED_FOR" => "203.0.113.1, 198.51.100.2, 10.0.0.1" }.compact), bad.inspect
    end
  end

  test "with no usable header the connection address stays" do
    assert_equal "127.0.0.1", address({})
    assert_equal "127.0.0.1", address("HTTP_X_FORWARDED_FOR" => "unknown")
  end

  test "Rails sees the same address and never raises over headers that disagree" do
    env = seen("HTTP_CF_CONNECTING_IP" => "203.0.113.9", "HTTP_CLIENT_IP" => "198.51.100.7",
      "HTTP_FORWARDED" => "for=198.51.100.8", "HTTP_X_FORWARDED_FOR" => "198.51.100.9")
    ip = nil
    ActionDispatch::RemoteIp.new(->(inner) { ip = ActionDispatch::Request.new(inner).remote_ip; [ 200, {}, [] ] }).call(env)

    assert_equal "203.0.113.9", ip
  end

  test "production puts it first" do
    source = Rails.root.join("config/environments/production.rb").read
    assert_match(/^  config\.middleware\.insert_before 0, ClientAddress$/, source)
  end
end
