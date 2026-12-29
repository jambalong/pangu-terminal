require "net/http"

module GameData
  # Small GET helper for the game data tools. Responses are kept under
  # tmp/game_data/cache so a check can be re-run without asking the sites again.
  class Http
    class Error < StandardError; end

    CACHE_DIR = Rails.root.join("tmp/game_data/cache")
    WORKERS = 4
    USER_AGENT = "game-data-check/1.0"

    def initialize(cache_dir: CACHE_DIR, max_age: 12.hours, pause: 0.1)
      @cache_dir = Pathname(cache_dir)
      @max_age = max_age
      @pause = pause
      @fetched = Concurrent::Set.new
    end

    def json(url)
      path = @cache_dir.join("#{Digest::SHA256.hexdigest(url)}.json")
      return JSON.parse(path.read) if path.exist? && (@fetched.include?(url) || path.mtime > @max_age.ago)

      body = get(url).force_encoding("UTF-8").delete_prefix("\uFEFF")
      data = JSON.parse(body)
      FileUtils.mkdir_p(@cache_dir)
      path.write(body)
      @fetched << url
      data
    rescue JSON::ParserError
      raise Error, "#{url} did not return JSON"
    end

    # Fetches several URLs into the cache, a few at a time.
    def warm(urls)
      queue = Queue.new(urls)
      queue.close
      WORKERS.times.map { Thread.new { while (url = queue.pop) do json(url) end } }.each(&:join)
    end

    def get(url, redirects = 3)
      sleep @pause
      uri = URI(url)
      response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: 10, read_timeout: 30) do |http|
        http.get(uri.request_uri, "User-Agent" => USER_AGENT)
      end

      case response
      when Net::HTTPSuccess then response.body
      when Net::HTTPRedirection
        raise Error, "#{url}: too many redirects" if redirects.zero?
        get(URI.join(url, response["location"]).to_s, redirects - 1)
      else raise Error, "#{url}: HTTP #{response.code}"
      end
    rescue SocketError, SystemCallError, IOError, Net::ProtocolError, Net::HTTPBadResponse, Timeout::Error, OpenSSL::SSL::SSLError => e
      raise Error, "#{url}: #{e.message}"
    end
  end
end
