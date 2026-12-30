module GameData
  # Turns an audit into the Markdown John reviews before any seed changes.
  class Report
    TYPE_ORDER = %w[boss_drop flower enemy_drop forgery_drop weekly_boss_drop].freeze

    def initialize(audit:, client:, news:)
      @audit = audit
      @client = client
      @news = news
    end

    def clean?
      @audit[:missing].values.all?(&:empty?) && @audit[:mismatches].empty? && warning_lines.empty?
    end

    def to_markdown
      @to_markdown ||= [ header, subjects("New Resonators", missing[:resonators]), subjects("New weapons", missing[:weapons]),
        materials, mismatches, warnings, banners ].compact.join("\n\n")
    end

    private

    def missing = @audit[:missing]

    def header
      counts = @audit[:checked].map { |kind, count| "#{count} #{kind}" }.join(", ")
      <<~MD.strip
        # Game data report
        Live version: #{@news.version || 'unknown'} (#{@news.patch_notes_url || 'no patch notes found'})
        Compared: #{counts}
        Not compared: drop rates, farming sources, Waveplate costs, EXP costs
        Result: #{clean? ? 'everything compared matches the game data' : 'differences found'}
      MD
    end

    def subjects(title, list)
      return if list.empty?

      "## #{title}\n\n" + list.map { |s| subject(s) }.join("\n\n")
    end

    def subject(record)
      facts = [ "#{record.rarity}-star", record.element, record.weapon_type ].compact.join(", ")
      lines = [ "### #{record.name}", "- #{facts}", "- In the official patch notes: #{announced?(record.name)}" ]
      lines << "- stat_a / stat_b: #{record.stats.join(' / ')}" if record.stats.any?
      by_type = record.costs.keys.excluding("Shell Credit").group_by { |name| item(name)&.material_type || "UNKNOWN" }
      (TYPE_ORDER + [ "UNKNOWN" ]).each { |type| lines << "- #{type}: #{by_type[type].join(', ')}" if by_type[type] }
      lines << "- Forgery region: #{region(by_type['forgery_drop'])}"
      lines << "- Source: #{record.url}"
      lines.join("\n")
    end

    def announced?(name)
      announced.include?(name) ? "yes" : "NO, check before adding"
    end

    def item(name)
      (@items ||= @client.items.index_by(&:name))[name]
    end

    def region(forgery_names)
      regions = WeaponTypeMaterial.joins(:material).where(materials: { name: forgery_names }).distinct.pluck(:region)
      regions.one? ? regions.first : "NEW (these materials are not in weapon_type_materials)"
    end

    def materials
      return if missing[:materials].empty?

      drops = @client.drops(missing[:materials])
      rows = missing[:materials].sort_by { |m| [ TYPE_ORDER.index(m.material_type) || 99, m.id ] }.map do |m|
        "| #{m.name} | #{m.rarity} | #{m.material_type} | #{drops[m.name].join('; ').presence || 'not stated'} | #{used_by(m.name)} |"
      end
      "## New materials\n\n| Name | Rarity | Type | Dropped by | Used by new |\n| --- | --- | --- | --- | --- |\n" + rows.join("\n")
    end

    def used_by(name)
      (missing[:resonators] + missing[:weapons]).select { |s| s.costs.key?(name) }.map(&:name).join(", ").presence || "-"
    end

    def mismatches
      return if @audit[:mismatches].empty?

      rows = @audit[:mismatches].map { |m| "| #{m[:name]} | #{m[:field]} | #{Array(m[:ours]).join(', ')} | #{Array(m[:game]).join(', ')} |" }
      "## Existing records that differ\n\n| Record | Field | Ours | Game |\n| --- | --- | --- | --- |\n" + rows.join("\n")
    end

    # Announced by the publisher but absent from the client data: that source is behind.
    def unknown_to_client
      announced - @audit[:known]
    end

    def announced
      @announced ||= @news.announced.map { |name| @client.local_name(name) }
    end

    def warnings
      "## Warnings\n\n" + warning_lines.join("\n") if warning_lines.any?
    end

    def warning_lines
      @warning_lines ||= build_warning_lines
    end

    def build_warning_lines
      lines = unknown_to_client.map { |name| "- #{name} is in the patch notes but not in the client data yet. Re-run later." }
      lines += @audit[:extra].map { |name| "- #{name} is in our database but not in the client data." }
      covered = EncoreClient.config["game_version"]
      if @news.version && @news.version != covered
        lines << "- The home page says GAME DATA #{covered}, but the live version is #{@news.version}. Once the seeds match, update game_version in config/game_data_sources.yml."
      end
      lines << "- No official patch notes found, so nothing here is confirmed as released." unless @news.version
      lines
    end

    def banners
      return if @news.banners.empty?

      "## Current banners\n\n" + @news.banners.map { |b|
        "- #{b.title}: #{(b.resonators + b.weapons).join(', ')} (#{b.durations.join('; ')}) #{b.url}"
      }.join("\n")
    end
  end
end
