# "I farmed this": works out what a number of runs of one place drops on average,
# lets the player correct each number, and adds them to their inventory.
#
#   log = RunLog.new(user: user, place: "15", runs: "3", got: { material_id => "20" })
#   log.problem          # nil, :unknown_place, :no_phase, :bad_runs or :no_drops
#   log.lines            # what the preview shows
#   log.valid?           # false fills log.errors and log.invalid_ids
#   log.apply!(token)    # :added, :stale or :invalid
#
# `place` is a source id, followed by the chosen reward for a simulation ("26-credit"),
# because one simulation run gives only one of them. `token` comes from the preview
# and covers the place and the quantities owned then, so a double submit is refused.
# It does not cover typed numbers or runs: correcting them must not make it stale.
# `user` is a User or a Guest.
class RunLog
  MAX_RUNS = 50
  SIMULATION = "simulation_challenge"
  REWARDS = { "credit" => "Shell Credit", "resonator_exp" => "Resonator EXP", "weapon_exp" => "Weapon EXP" }.freeze
  PLACE_FORMAT = /\A(\d{1,9})(?:-(#{REWARDS.keys.join("|")}))?\z/

  # average is nil when no rate is known. quantity is what was typed when unreadable.
  Line = Data.define(:material, :average, :quantity, :owned)

  def self.place_key(source_id:, source_type:, material_type:)
    source_type == SIMULATION ? "#{source_id}-#{material_type}" : source_id.to_s
  end

  def self.place_name(name, source_type, material_type)
    source_type == SIMULATION ? "#{name}: #{REWARDS.fetch(material_type)}" : name
  end

  attr_reader :place, :source, :errors, :invalid_ids

  def initialize(user:, place:, runs: nil, got: {})
    @user = user
    @place = place.to_s
    @raw_runs = runs.to_s
    @got = got.to_h.stringify_keys
    @errors = []
    @invalid_ids = []
    find_place
  end

  def name
    self.class.place_name(source.name, source.source_type, @reward) if source
  end

  # An Integer, or what was typed when it cannot be read.
  def runs
    return 1 if @raw_runs.strip.empty?

    Integer(@raw_runs, 10, exception: false) || @raw_runs
  end

  def problem
    if source.nil? then :unknown_place
    elsif @user.sol3_phase.nil? then :no_phase
    elsif !(runs.is_a?(Integer) && runs.between?(1, MAX_RUNS)) then :bad_runs
    elsif rates.empty? then :no_drops
    end
  end

  def lines
    @lines ||= problem ? [] : build_lines
  end

  def valid?
    @errors = []
    @invalid_ids = []

    case problem
    when :bad_runs then @errors << "Runs must be a whole number from 1 to #{MAX_RUNS}."
    when nil then validate_lines
    end

    problem.nil? && @errors.empty?
  end

  def token
    Digest::SHA256.hexdigest([ place, lines.map { |line| [ line.material.id, line.owned ] } ].to_json)
  end

  def apply!(preview_token)
    return :invalid unless valid?

    result = :stale
    InventoryItem.transaction(requires_new: true) do
      # Read again under the lock, so another save cannot be lost.
      @owned = @user.lock_inventory(lines.map { |line| line.material.id })
      @lines = nil
      raise ActiveRecord::Rollback unless ActiveSupport::SecurityUtils.secure_compare(token, preview_token.to_s)

      unless valid?
        result = :invalid
        raise ActiveRecord::Rollback
      end

      added = lines.select { |line| line.quantity.positive? }
      @user.save_inventory(added.to_h { |line| [ line.material.id, line.owned + line.quantity ] })
      result = :added
    end
    result
  end

  private

  # A simulation needs a reward and no other place takes one.
  def find_place
    id, reward = PLACE_FORMAT.match(@place)&.captures
    found = id && Source.find_by(id: id)
    return unless found && (found.source_type == SIMULATION) == reward.present?

    @source = found
    @reward = reward
  end

  # { material_type => { rarity => average per run } } for this place.
  def rates
    @rates ||= begin
      by_type = DropRate.averages([ source.id ], @user.sol3_phase).transform_keys { |_source_id, type| type }
      @reward ? by_type.slice(@reward) : by_type
    end
  end

  def build_lines
    drops = dropped_materials.map { |material| [ material, rates.fetch(material.material_type).fetch(material.rarity) * runs ] }
    # EXP simulations also give a little Shell Credit, at a rate we do not have.
    drops << [ Material.find_by!(material_type: "credit"), nil ] if @reward && @reward != "credit"

    @owned ||= @user.inventory_items.where(material_id: drops.map { |material, _| material.id }).pluck(:material_id, :quantity).to_h

    drops.map do |material, average|
      Line.new(material: material, average: average, quantity: quantity_for(material, average), owned: @owned.fetch(material.id, 0))
    end
  end

  # The place's own materials by rarity, then Shell Credit, Resonator EXP and Weapon EXP.
  def dropped_materials
    shared, own = rates.keys.partition { |type| type.in?(FarmingRoute::SIMULATION_TYPES) }
    # Bosses give EXP items that are not among their own materials.
    materials = Material.where(material_type: shared).to_a
    materials += source.materials.where(material_type: own).to_a if own.any?

    materials.select { |material| rates.fetch(material.material_type).key?(material.rarity) }.sort_by do |material|
      [ FarmingRoute::SIMULATION_TYPES.index(material.material_type)&.succ || 0, material.rarity, material.id ]
    end
  end

  def quantity_for(material, average)
    key = material.id.to_s
    return average&.round || 0 unless @got.key?(key) # half up, once per material

    raw = @got[key].to_s
    return 0 if raw.strip.empty?

    QuantityParser.parse(raw, suffixes: true) || raw
  end

  def validate_lines
    lines.each do |line|
      message =
        if !line.quantity.is_a?(Integer)
          "enter a whole number, such as 12, 1,200 or 25k."
        elsif line.owned + line.quantity > QuantityParser::MAX
          "that would take you over #{ActiveSupport::NumberHelper.number_to_delimited(QuantityParser::MAX)}."
        end
      next unless message

      @errors << "#{line.material.name}: #{message}"
      @invalid_ids << line.material.id
    end

    @errors << "Enter at least one quantity to add." if @errors.empty? && lines.all? { |line| line.quantity.zero? }
  end
end
