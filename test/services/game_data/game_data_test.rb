require "test_helper"

# The game data checker, driven with canned responses (no network).
class GameDataTest < ActiveSupport::TestCase
  class FakeHttp
    def initialize(pages) = @pages = pages
    def json(url) = @pages.fetch(url)
    def warm(_urls) = nil

    def get(url)
      @pages.fetch(url) { raise GameData::Http::Error, "#{url}: HTTP 404" }
    end
  end

  BASE = "https://game.test".freeze
  NEWS = "https://news.test".freeze
  SKILL_TYPES = [ "Normal Attack", "Resonance Skill", "Resonance Liberation", "Intro Skill", "Forte Circuit" ].freeze

  # Builds API pages for one seeded Resonator whose costs match our planner.
  def pages(resonator: {}, tree: %w[Crit.\ Rate+ ATK+], extra_items: [], skills: nil, costs: aalto_costs)
    items = Material.where(material_type: GameData::EncoreClient::MATERIAL_TYPES.values + [ "credit" ]).order(:id).map do |m|
      type = GameData::EncoreClient::MATERIAL_TYPES.key(m.material_type)
      { "Id" => m.name == "Shell Credit" ? 2 : 1000 + m.id, "Name" => m.name, "QualityId" => m.rarity, "TypeId" => type || 2, "Icon" => nil }
    end + extra_items
    ids = items.to_h { |i| [ i["Name"], i["Id"] ] }
    row = { "Id" => 1, "Name" => "Aalto", "QualityId" => 4, "Element" => { "Name" => "Aero" }, "WeaponType" => { "Name" => "Pistols" } }.merge(resonator)

    {
      "#{BASE}/item" => { "itemList" => items },
      "#{BASE}/character" => { "roleList" => [ row ] },
      "#{BASE}/weapon" => { "weapons" => [] },
      "#{BASE}/character/1" => {
        "Breaches" => [ { "BreachConsume" => costs.map { |name, quantity| { "Key" => ids.fetch(name), "Value" => quantity } } } ],
        "Skills" => skills || SKILL_TYPES.map { |type| { "SkillType" => type, "Icon" => "#{type}.webp", "Consumes" => [] } },
        "SkillTree" => tree.map { |title| { "PropertyNodeTitle" => title, "Consume" => [] } }
      }
    }
  end

  def aalto_costs
    aalto = Resonator.find_by!(name: "Aalto")
    levels = GameData::Audit::SKILLS
    totals = ResonatorAscensionPlanner.call(resonator: aalto, current_level: 90, target_level: 90, current_ascension_rank: 6, target_ascension_rank: 6,
      current_skill_levels: levels.index_with(1), target_skill_levels: levels.index_with(10),
      forte_node_upgrades: ResonatorAscensionPlanner::FORTE_NODES_MAP.keys.index_with(1))
    ResonatorAscensionCost.find_each do |cost|
      map = ResonatorMaterialMap.find_by(resonator: aalto, material_type: cost.material_type, rarity: cost.rarity)
      totals[map&.material_id || Material.find_by!(name: "Shell Credit").id] += cost.quantity
    end
    totals.transform_keys { |id| Material.find(id).name }
  end

  def aalto_tree
    icons = Resonator.find_by!(name: "Aalto").forte_icons["stat_icons"].values.map { |path| File.basename(path, ".*") }
    icons.map { |key| "#{GameData::EncoreClient::STATS.key(key)}+" }
  end

  def client(pages) = GameData::EncoreClient.new(http: FakeHttp.new(pages), base: BASE, aliases: { "Rover: Aero" => "Rover-Aero" })
  def audit(pages) = GameData::Audit.call(client: client(pages), ignore: [])

  test "a record that matches the game data has no differences" do
    result = audit(pages(tree: aalto_tree))

    assert_empty result[:mismatches]
    assert_empty result[:missing].values.flatten
  end

  test "reports a Resonator and a material we do not have" do
    item = { "Id" => 9, "Name" => "Brand New Core", "QualityId" => 2, "TypeId" => 13, "Icon" => nil }
    result = audit(pages(resonator: { "Name" => "Newcomer" }, extra_items: [ item ]))

    assert_equal [ "Newcomer" ], result[:missing][:resonators].map(&:name)
    assert_equal [ "Brand New Core" ], result[:missing][:materials].map(&:name)
  end

  test "reports a wrong weapon type and a wrong cost" do
    costs = aalto_costs
    credits = costs["Shell Credit"]
    result = audit(pages(tree: aalto_tree, resonator: { "WeaponType" => { "Name" => "Sword" } }, costs: costs.merge("Shell Credit" => credits + 1)))

    assert_equal [ { name: "Aalto", field: "weapon_type", ours: "Pistols", game: "Sword" },
      { name: "Aalto", field: "cost: Shell Credit", ours: credits, game: credits + 1 } ], result[:mismatches]
  end

  test "an unmapped material is listed as a difference instead of stopping the check" do
    game = pages(tree: aalto_tree)
    boss = ResonatorMaterialMap.find_by!(resonator: Resonator.find_by!(name: "Aalto"), material_type: "boss_drop")
    boss.delete

    fields = audit(game)[:mismatches].map { |mismatch| mismatch.slice(:name, :field, :ours) }

    assert_equal [ { name: "Aalto", field: "cost: #{boss.material.name}", ours: 0 } ], fields
  end

  test "uses our name for aliased records and leaves out 1 to 3 star ones" do
    assert_equal [ "Rover-Aero" ], client(pages(resonator: { "Name" => "Rover: Aero" })).resonators.map(&:name)
    assert_empty client(pages(resonator: { "QualityId" => 3 })).resonators
  end

  test "reads both stat label spellings" do
    assert_equal %w[crit_rate hp], client(pages(tree: [ "Crit. Rate Up", "HP Up" ])).resonators.first.stats
  end

  test "counts a repeated skill once and skips inherent skills without a cost" do
    cost = [ { "Consume" => [ { "Key" => 2, "Value" => 100 } ] } ]
    skills = [ { "SkillType" => "Normal Attack", "Icon" => "a", "Consumes" => cost }, { "SkillType" => "Normal Attack", "Icon" => "b", "Consumes" => cost },
      { "SkillType" => "Inherent Skill", "Icon" => "cook", "Consumes" => [ { "Consume" => [] } ] },
      { "SkillType" => "Inherent Skill", "Icon" => "c", "Consumes" => cost } ]
    subject = client(pages(skills: skills, costs: {})).resonators.first

    assert_equal 200, subject.costs["Shell Credit"]
    assert_equal({ "basic_attack" => "a", "inherent_skill_1" => "c" }, subject.skill_icons)
  end

  test "orders stats by node id and reports swapped ones" do
    data = pages
    first, second = aalto_tree
    data["#{BASE}/character/1"]["SkillTree"] = [ { "Id" => 2, "PropertyNodeTitle" => second, "Consume" => [] }, { "Id" => 1, "PropertyNodeTitle" => first, "Consume" => [] } ]
    assert_empty audit(data)[:mismatches]

    assert_equal [ "stats" ], audit(pages(tree: aalto_tree.reverse))[:mismatches].map { |m| m[:field] }
  end

  test "reports a farmed material the game does not have" do
    Material.create!(name: "Made Up Core", rarity: 2, material_type: "enemy_drop", category: "Weapon and Skill Material")
    data = pages
    data["#{BASE}/item"]["itemList"].reject! { |i| i["Name"] == "Made Up Core" }

    assert_includes audit(data)[:extra], "Made Up Core"
  end

  test "an announced name we ignore or call something else is not reported as missing" do
    data = client(pages(resonator: { "Name" => "Rover: Aero" }))
    feed = Struct.new(:announced, :version, :patch_notes_url, :banners).new([ "Rover: Aero" ], "4.0", nil, [])
    [ [], [ "Rover-Aero" ] ].each do |ignore|
      markdown = GameData::Report.new(audit: GameData::Audit.call(client: data, ignore: ignore), client: data, news: feed).to_markdown
      assert_not_includes markdown, "not in the client data yet"
    end
  end

  def news(convene: "Version 4.0 Featured Resonator/Weapon Convene: Phase I")
    GameData::OfficialNews.new(base: NEWS, http: FakeHttp.new(
      "#{NEWS}/ArticleMenu.json" => [
        { "articleId" => 1, "articleTitle" => "Patch Notes for Version 3.8: Old", "startTime" => "2026-11-12" },
        { "articleId" => 2, "articleTitle" => "Patch Notes for Version 4.0: New", "startTime" => "2026-12-22" },
        { "articleId" => 3, "articleTitle" => "[#{convene}]", "startTime" => "2026-12-21" }
      ],
      "#{NEWS}/article/2.json" => { "articleContent" => "<p>✦New Resonators✦</p><p>5-Star Resonator: Newcomer (Fusion/Sword)</p><p>✦New Weapons✦</p><p>4-Star Weapon: Old Fang (Broadblade)</p><p>✦New Area✦</p>" },
      "#{NEWS}/article/3.json" => { "articleContent" => "<p>5-Star Resonator: Newcomer, 4-Star Resonators: A</p><p>✦Duration✦</p><p>now - 2027-01-14</p><p>✦Eligibility✦</p>" }
    ))
  end

  test "reads the live version, announced names and banners from the official feed" do
    assert_equal "4.0", news.version
    assert_equal [ "Newcomer", "Old Fang" ], news.announced
    travel_to Date.new(2027, 1, 14) do
      assert_equal [ [ "Newcomer" ], [ "now - 2027-01-14" ] ], [ news.banners.first.resonators, news.banners.first.durations ]
      assert_empty news(convene: "Version 3.8 Featured Resonator/Weapon Convene: Phase I").banners
    end
    travel_to(Date.new(2027, 1, 15)) { assert_empty news.banners }
  end

  test "the report says what is confirmed and is not clean while the client data lags the patch notes" do
    data = client(pages(resonator: { "Name" => "Newcomer" }))
    report = GameData::Report.new(audit: GameData::Audit.call(client: data, ignore: []), client: data, news: news)
    assert_includes report.to_markdown, "### Newcomer"
    assert_includes report.to_markdown, "In the official patch notes: yes"
    assert_includes report.to_markdown, "Old Fang is in the patch notes but not in the client data yet"

    current = client(pages(tree: aalto_tree))
    assert_not GameData::Report.new(audit: GameData::Audit.call(client: current, ignore: []), client: current, news: news).clean?
  end

  test "the report warns while the version on the home page differs from the live one" do
    source = client(pages(tree: aalto_tree))
    config = GameData::EncoreClient.config
    covered = config["game_version"]
    report = -> { GameData::Report.new(audit: GameData::Audit.call(client: source, ignore: []), client: source, news: news).to_markdown }

    config["game_version"] = "4.0"
    assert_not_includes report.call, "The home page says"
    config["game_version"] = "3.8"
    assert_includes report.call, "The home page says GAME DATA 3.8, but the live version is 4.0."
  ensure
    config["game_version"] = covered
  end

  # A canned weapon: every enemy and forgery cost one rank needs, as the API lists them.
  def weapon_pages(name:, consume: [], gold: 0)
    pages(tree: aalto_tree).merge(
      "#{BASE}/weapon" => { "weapons" => [ { "Id" => 7, "Name" => name, "QualityId" => 4, "TypeName" => "Pistols", "Icon" => nil } ] },
      "#{BASE}/weapon/7" => { "Breaches" => [ { "Consume" => consume, "GoldConsume" => gold } ] }
    )
  end

  test "compares weapon costs with the weapon planner" do
    cadenza = Weapon.find_by!(name: "Cadenza")
    credits = WeaponAscensionCost.where(weapon_rarity: 4, material_type: "credit").sum(:quantity)
    result = audit(weapon_pages(name: "Cadenza", gold: credits))

    assert_equal "Pistols", cadenza.weapon_type
    assert_equal [ "Cadenza" ], result[:mismatches].map { |m| m[:name] }.uniq
    assert_not_includes result[:mismatches].map { |m| m[:field] }, "cost: Shell Credit"
    assert result[:mismatches].all? { |m| m[:ours].positive? && m[:game].zero? }
  end

  test "the report lists new weapons and materials with their drops, and what differs" do
    item = { "Id" => 9, "Name" => "Brand New Shell", "QualityId" => 2, "TypeId" => 42, "Icon" => nil }
    data = weapon_pages(name: "New Pistols", consume: [ { "Key" => 9, "Value" => 6 }, { "Key" => 999_999_999, "Value" => 1 } ])
    data["#{BASE}/item"]["itemList"] << item
    data["#{BASE}/item/9"] = { "AccessDescriptions" => [ "Forgery Challenge: Somewhere", "Synthesis - Conversion", "Supply Pack" ] }
    data["#{BASE}/character"]["roleList"].first["QualityId"] = 5
    source = client(data)
    markdown = GameData::Report.new(audit: GameData::Audit.call(client: source, ignore: []), client: source, news: news).to_markdown

    assert_includes markdown, "### New Pistols"
    assert_includes markdown, "In the official patch notes: NO, check before adding"
    assert_includes markdown, "Forgery region: NEW"
    assert_includes markdown, "- UNKNOWN: item 999999999"
    assert_includes markdown, "| Brand New Shell | 2 | forgery_drop | Forgery Challenge: Somewhere | New Pistols |"
    assert_includes markdown, "| Aalto | rarity | 4 | 5 |"
    assert_includes markdown, "is in our database but not in the client data"
  end

  # Stands in for ImageMagick, which CI does not have: copies the source to the
  # last argument ("png:/path"), or fails when the source says "broken".
  def with_fake_magick
    Dir.mktmpdir do |bin|
      script = File.join(bin, "magick")
      File.write(script, <<~SH)
        #!/bin/sh
        source="$1"
        for last; do :; done
        if grep -q broken "$source"; then echo "bad image" >&2; exit 1; fi
        cp "$source" "${last#*:}"
      SH
      File.chmod(0o755, script)
      original = ENV["PATH"]
      ENV["PATH"] = "#{bin}:#{original}"
      yield
    ensure
      ENV["PATH"] = original
    end
  end

  def icon_client(icons)
    data = pages
    data["#{BASE}/item"]["itemList"].each { |i| i["Icon"] = icons[i["Name"]] }
    client(data)
  end

  test "image fallback saves icons, uses the mirror, keeps existing files and reports failures" do
    icon = ->(name) { "https://icons.test/Common/Image/#{name}.webp" }
    source = icon_client("Shell Credit" => icon["Direct"], "Belle Poppy" => icon["Mirrored"], "Iris" => icon["Broken"], "Nova" => icon["Gone"])
    http = FakeHttp.new(icon["Direct"] => "direct", "https://mirror.test/Mirrored.avif" => "mirrored", icon["Broken"] => "broken")

    Dir.mktmpdir do |root|
      kept = File.join(root, "images/resonators/aalto.png")
      FileUtils.mkdir_p(File.dirname(kept))
      File.write(kept, "mine")
      result = with_fake_magick { GameData::ImageFallback.call(client: source, http: http, root: root, mirror: "https://mirror.test") }
      failed = result[:failed].to_h

      assert_equal %w[/images/materials/belle-poppy.png /images/materials/shell-credit.png], result[:saved].sort
      assert_equal "direct", File.read(File.join(root, "images/materials/shell-credit.png"))
      assert_equal "mirrored", File.read(File.join(root, "images/materials/belle-poppy.png"))
      assert_equal "mine", File.read(kept)
      assert_match "ImageMagick failed: bad image", failed["/images/materials/iris.png"]
      assert_match "HTTP 404", failed["/images/materials/nova.png"]
      assert_equal "no icon in the game data", failed["/images/resonators/baizhi.png"]
    end
  end

  test "image fallback dry run writes nothing" do
    source = icon_client("Shell Credit" => "https://icons.test/Common/Image/Direct.webp")
    Dir.mktmpdir do |root|
      result = GameData::ImageFallback.call(client: source, http: FakeHttp.new({}), root: root, dry_run: true)
      assert_includes result[:saved], "/images/materials/shell-credit.png"
      assert_empty Dir.children(root)
    end
  end

  test "the config names both sources and every exception is a string" do
    config = GameData::EncoreClient.config
    assert config.values_at("encore", "official_news", "icon_mirror").all? { |url| url.start_with?("https://") }
    assert config["ignore"].all?(String)
  end

  test "the report says so when there are no official patch notes" do
    quiet = GameData::OfficialNews.new(base: NEWS, http: FakeHttp.new("#{NEWS}/ArticleMenu.json" => []))
    source = client(pages(tree: aalto_tree))
    report = GameData::Report.new(audit: GameData::Audit.call(client: source, ignore: []), client: source, news: quiet)

    assert_includes report.to_markdown, "Live version: unknown (no patch notes found)"
    assert_includes report.to_markdown, "No official patch notes found, so nothing here is confirmed as released."
    assert_not report.clean?
  end
end
