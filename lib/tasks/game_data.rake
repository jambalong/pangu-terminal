namespace :game_data do
  desc "Compare the local database with live game data (read-only; FRESH=1 skips the cache). Exits 1 when they differ"
  task check: :environment do
    http = GameData::Http.new(max_age: ENV["FRESH"] == "1" ? 0.seconds : 12.hours)
    client = GameData::EncoreClient.new(http: http)
    report = GameData::Report.new(audit: GameData::Audit.call(client: client), client: client, news: GameData::OfficialNews.new(http: http))

    path = Rails.root.join("tmp/game_data/report.md")
    FileUtils.mkdir_p(path.dirname)
    path.write(report.to_markdown)
    puts report.to_markdown
    puts "\nSaved to #{path}"
    exit 1 unless report.clean?
  end

  desc "Download image files still missing after images:download and forte:download_skill_icons (DRY_RUN=1)"
  task download_images: :environment do
    result = GameData::ImageFallback.call(dry_run: ENV["DRY_RUN"].present?)
    result[:saved].each { |path| puts "  #{ENV['DRY_RUN'].present? ? 'would save' : 'saved'} #{path}" }
    result[:failed].each { |path, reason| puts "  FAILED #{path}: #{reason}" }
    puts "Done. saved=#{result[:saved].size} failed=#{result[:failed].size}"
    exit 1 if result[:failed].any?
  end
end
