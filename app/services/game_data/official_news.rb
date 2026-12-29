module GameData
  # Reads the publisher's own news feed: the live version, its patch notes and the
  # current Convene (banner) announcements. Used to confirm that something found in
  # the game client data is really part of the released version.
  class OfficialNews
    Banner = Data.define(:title, :resonators, :weapons, :durations, :url)

    PATCH_NOTES = /\APatch Notes for Version (\d+\.\d+)/i
    CONVENE = /Featured Resonator\/Weapon Convene/i

    def initialize(http: Http.new, base: EncoreClient.config["official_news"])
      @http = http
      @base = base
    end

    def version
      patch_notes && patch_notes["articleTitle"][PATCH_NOTES, 1]
    end

    def patch_notes_url
      patch_notes && article_url(patch_notes)
    end

    def patch_notes_text
      @patch_notes_text ||= patch_notes ? text_of(patch_notes) : ""
    end

    # New Resonators and weapons named in the patch notes ("5-Star Resonator: Anna (Fusion/Rectifier)").
    def announced
      section = patch_notes_text[/✦\s*New Resonators\s*✦.*?(?=✦\s*New Area|\z)/m].to_s
      section.scan(/[45]-Star (?:Resonator|Weapon): (.+?) \(/).flatten.uniq
    end

    def banners
      convenes = articles.select { |a| a["articleTitle"].match?(CONVENE) && a["articleTitle"].include?("Version #{version} ") }
      convenes.map do |article|
        text = text_of(article)
        Banner.new(title: article["articleTitle"].delete("[]"),
          resonators: text.scan(/5-Star Resonator: ([^,!]+?),/).flatten.uniq,
          weapons: text.scan(/5-Star Weapon: ([^,!]+?),/).flatten.uniq,
          durations: text.scan(/✦\s*Duration\s*✦\s*(.+?)\s*✦/).flatten.uniq, url: article_url(article))
      end.reject { |banner| ended?(banner) }
    end

    private

    # The last date in each duration is its end; without one, keep the banner.
    def ended?(banner)
      ends = banner.durations.filter_map { |duration| duration.scan(/\d{4}-\d{2}-\d{2}/).last&.to_date }
      ends.any? && ends.max < Date.current
    end

    def articles
      @articles ||= @http.json("#{@base}/ArticleMenu.json").sort_by { |a| a["startTime"].to_s }.reverse
    end

    def patch_notes
      @patch_notes ||= articles.find { |a| a["articleTitle"].match?(PATCH_NOTES) }
    end

    def article_url(article)
      "#{@base}/article/#{article['articleId']}.json"
    end

    def text_of(article)
      html = @http.json(article_url(article))["articleContent"].to_s
      Nokogiri::HTML.fragment(html.gsub("<", " <")).text.gsub(/[[:space:]]+/, " ").strip
    end
  end
end
