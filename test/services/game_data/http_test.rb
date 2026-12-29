require "test_helper"
require "socket"

# The download helper against a real local server, so redirects, errors and the
# cache are exercised for real.
class GameDataHttpTest < ActiveSupport::TestCase
  setup do
    @requests = Queue.new
    @server = TCPServer.new("127.0.0.1", 0)
    @base = "http://127.0.0.1:#{@server.addr[1]}"
    @thread = Thread.new { loop { serve(@server.accept) } }
    @dir = Dir.mktmpdir
    @http = GameData::Http.new(cache_dir: @dir, pause: 0)
  end

  teardown do
    @thread.kill
    @server.close
    FileUtils.remove_entry(@dir)
  end

  def serve(socket)
    path = socket.gets.split[1]
    nil until socket.gets.strip.empty?
    @requests << path
    return socket.close if path == "/dropped"

    status, headers, body = case path
    when "/moved" then [ "302 Found", "Location: /data\r\n", "" ]
    when "/loop" then [ "302 Found", "Location: /loop\r\n", "" ]
    when "/missing" then [ "404 Not Found", "", "" ]
    when "/page" then [ "200 OK", "", "<html>" ]
    else [ "200 OK", "", "\uFEFF{\"path\":\"#{path}\"}" ]
    end
    socket.write "HTTP/1.1 #{status}\r\n#{headers}Content-Length: #{body.bytesize}\r\nConnection: close\r\n\r\n#{body}"
    socket.close
  end

  test "reads JSON once and then uses the cache" do
    2.times { assert_equal({ "path" => "/data" }, @http.json("#{@base}/data")) }
    assert_equal 1, @requests.size
  end

  test "asks again when the cache is too old" do
    fresh = -> { GameData::Http.new(cache_dir: @dir, max_age: 0.seconds, pause: 0) }
    2.times { fresh.call.json("#{@base}/data") }
    assert_equal 2, @requests.size
  end

  test "asks for a page only once per run, even without a cache" do
    fresh = GameData::Http.new(cache_dir: @dir, max_age: 0.seconds, pause: 0)
    fresh.warm([ "#{@base}/data" ])
    fresh.json("#{@base}/data")
    assert_equal 1, @requests.size
  end

  test "warm fills the cache for several pages" do
    urls = %w[a b c d e].map { |path| "#{@base}/#{path}" }
    @http.warm(urls)
    urls.each { |url| @http.json(url) }
    assert_equal 5, @requests.size
  end

  test "follows a redirect but not an endless one" do
    assert_includes @http.get("#{@base}/moved"), "/data"
    assert_match "too many redirects", assert_raises(GameData::Http::Error) { @http.get("#{@base}/loop") }.message
  end

  test "names the page when it is missing, not JSON or unreachable" do
    assert_match "/missing: HTTP 404", assert_raises(GameData::Http::Error) { @http.get("#{@base}/missing") }.message
    assert_match "/page did not return JSON", assert_raises(GameData::Http::Error) { @http.json("#{@base}/page") }.message

    assert_raises(GameData::Http::Error) { @http.get("#{@base}/dropped") }

    closed = TCPServer.new("127.0.0.1", 0)
    url = "http://127.0.0.1:#{closed.addr[1]}/"
    closed.close
    assert_raises(GameData::Http::Error) { @http.get(url) }
  end
end
