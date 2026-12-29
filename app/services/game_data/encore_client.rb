module GameData
  # Reads Resonators, weapons and materials from the encore.moe API (values taken
  # from the game client) and returns them in this app's terms.
  class EncoreClient
    Subject = Data.define(:id, :name, :rarity, :element, :weapon_type, :stats, :costs, :icon, :skill_icons, :url)
    Item = Data.define(:id, :name, :rarity, :material_type, :icon, :url)

    # Item TypeId => our material_type. Other item types are not farmed for plans.
    MATERIAL_TYPES = {
      7 => "boss_drop", 8 => "weekly_boss_drop", 13 => "enemy_drop", 42 => "forgery_drop", 45 => "flower"
    }.freeze
    CREDIT_ID = 2
    MIN_RARITY = 4
    NOT_A_DROP = /\A(Supply Pack|Synthesis|Item Exchange|Overworld Collection|Collection Spots|Forgery Challenge\z)/

    STATS = {
      "ATK" => "atk", "HP" => "hp", "DEF" => "def", "Crit. Rate" => "crit_rate", "Crit. DMG" => "crit_dmg",
      "Healing Bonus" => "healing_bonus", "Aero DMG Bonus" => "aero_dmg", "Fusion DMG Bonus" => "fusion_dmg",
      "Glacio DMG Bonus" => "glacio_dmg", "Havoc DMG Bonus" => "havoc_dmg", "Spectro DMG Bonus" => "spectro_dmg",
      "Electro DMG Bonus" => "electro_dmg"
    }.freeze

    SKILLS = {
      "Normal Attack" => "basic_attack", "Resonance Skill" => "resonance_skill", "Forte Circuit" => "forte_circuit",
      "Resonance Liberation" => "resonance_liberation", "Intro Skill" => "intro_skill"
    }.freeze

    def self.config
      @config ||= YAML.safe_load_file(Rails.root.join("config/game_data_sources.yml"))
    end

    def initialize(http: Http.new, base: self.class.config["encore"], aliases: self.class.config["aliases"])
      @http = http
      @base = base
      @aliases = aliases || {}
    end

    def items
      @items ||= @http.json("#{@base}/item").fetch("itemList").filter_map do |row|
        type = MATERIAL_TYPES[row["TypeId"]] || ("credit" if row["Id"] == CREDIT_ID)
        next unless type

        Item.new(id: row["Id"], name: local_name(row["Name"]), rarity: row["QualityId"], material_type: type,
          icon: row["Icon"], url: "#{@base}/item/#{row['Id']}")
      end
    end

    # What drops each item, in the game's own words, without shops and synthesis.
    def drops(wanted)
      @http.warm(wanted.map(&:url))
      wanted.to_h { |item| [ item.name, Array(@http.json(item.url)["AccessDescriptions"]).grep_v(NOT_A_DROP) ] }
    end

    # The two Rover bodies share one record per element, hence uniq.
    def resonators
      rows = @http.json("#{@base}/character").fetch("roleList")
      subjects(rows, "character").map { |row| resonator(row) }
    end

    def weapons
      rows = @http.json("#{@base}/weapon").fetch("weapons")
      subjects(rows, "weapon").map { |row| weapon(row) }
    end

    # The name our seeds use for a game or patch notes name.
    def local_name(name)
      @aliases.fetch(name.strip, name.strip)
    end

    private

    def subjects(rows, path)
      rows.select { |row| row["QualityId"] >= MIN_RARITY }.uniq { |row| row["Name"] }
          .tap { |kept| @http.warm(kept.map { |row| "#{@base}/#{path}/#{row['Id']}" }) }
    end

    def item_by_id
      @item_by_id ||= items.index_by(&:id)
    end

    def resonator(row)
      url = "#{@base}/character/#{row['Id']}"
      detail = @http.json(url)
      skills = detail["Skills"]
      consumed = detail["Breaches"].flat_map { |b| b["BreachConsume"] || [] } +
        forte_skills(skills).flat_map { |s| s["Consumes"].flat_map { |c| c["Consume"] || [] } } +
        detail["SkillTree"].flat_map { |node| node["Consume"] || [] }

      Subject.new(id: row["Id"], name: local_name(row["Name"]), rarity: row["QualityId"],
        element: row.dig("Element", "Name"), weapon_type: row.dig("WeaponType", "Name"),
        stats: detail["SkillTree"].sort_by { |node| node["Id"].to_i }.map { |node| stat_key(node["PropertyNodeTitle"]) }.uniq,
        costs: totals(consumed), icon: detail["RoleHeadIconLarge"] || row["RoleHeadIcon"],
        skill_icons: skill_icons(skills), url: url)
    end

    def weapon(row)
      url = "#{@base}/weapon/#{row['Id']}"
      detail = @http.json(url)
      breaches = detail["Breaches"]
      costs = totals(breaches.flat_map { |b| b["Consume"] || [] })
      costs["Shell Credit"] += breaches.sum { |b| b["GoldConsume"].to_i }

      Subject.new(id: row["Id"], name: local_name(row["Name"]), rarity: row["QualityId"], element: nil,
        weapon_type: row["TypeName"], stats: [], costs: costs, icon: row["Icon"], skill_icons: {}, url: url)
    end

    # Unknown items keep their id as the name so they show up in the report.
    def totals(consumed)
      consumed.each_with_object(Hash.new(0)) do |cost, sum|
        sum[item_by_id[cost["Key"]]&.name || "item #{cost['Key']}"] += cost["Value"]
      end
    end

    def stat_key(title)
      label = title.to_s.sub(/(\+| Up)\z/, "").strip
      STATS.fetch(label, label)
    end

    # The skills a player levels: the first of each kind (the data repeats some for
    # Rover) and the two inherent skills that cost something (cooking perks do not).
    def forte_skills(skills)
      main = skills.select { |s| SKILLS.key?(s["SkillType"]) }.uniq { |s| s["SkillType"] }
      inherent = skills.select { |s| s["SkillType"] == "Inherent Skill" && (s["Consumes"] || []).any? { |c| c["Consume"].present? } }
      main + inherent.first(2)
    end

    def skill_icons(skills)
      main, inherent = forte_skills(skills).partition { |s| SKILLS.key?(s["SkillType"]) }
      main.to_h { |s| [ SKILLS[s["SkillType"]], s["Icon"] ] }
          .merge(inherent.each.with_index(1).to_h { |s, i| [ "inherent_skill_#{i}", s["Icon"] ] })
    end
  end
end
