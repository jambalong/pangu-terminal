# What it costs to raise a Resonator or weapon from its current level and rank to
# the target ones: { material_id => quantity }. Each subclass defines
# material_maps, level_costs, ascension_costs and exp_item.
class AscensionPlanner < ApplicationService
  include MissingMaterialReporting

  class ValidationError < StandardError; end

  ERRORS = {
    no_change: "Nothing changed. Update at least one target.",
    level_range: "%{label} level must be 1 to 90, got %{level}.",
    level_downgrade: "Target level (%{target}) can't be lower than current level (%{current}).",
    rank_downgrade: "Target rank (%{target}) can't be lower than current rank (%{current}).",
    unknown_rank: "%{label} rank must be 0 to 6, got %{rank}.",
    above_cap: "%{label} level %{level} is above the maximum for rank %{rank} (%{max}).",
    below_rank: "%{label} level must be at least %{min} for rank %{rank}, got %{level}."
  }.freeze

  # Highest level at each ascension rank.
  ASCENSION_LEVEL_CAPS = {
    0 => 20, 1 => 40, 2 => 50, 3 => 60, 4 => 70, 5 => 80, 6 => 90
  }.freeze

  def initialize(subject:, current_level:, target_level:, current_ascension_rank:, target_ascension_rank:)
    @subject = subject
    @current_level = current_level.to_i
    @target_level = target_level.to_i
    @current_ascension_rank = current_ascension_rank.to_i
    @target_ascension_rank = target_ascension_rank.to_i
    @materials_totals = Hash.new(0)
  end

  def call
    errors = validation_errors
    raise ValidationError, errors.join("|") if errors.any?

    @subject_materials = material_maps.to_a
    @forgery_materials = WeaponTypeMaterial.where(weapon_type: @subject.weapon_type, region: @subject.region).to_a

    add_all_costs
    @materials_totals
  rescue ValidationError
    raise
  rescue => e
    Rails.logger.error("#{self.class.name} Error: #{e.message}")
    raise
  end

  private

  def validation_errors
    [ *no_change_errors, *level_range_errors, *downgrade_errors, *level_cap_errors ]
  end

  def no_change_errors
    changed? ? [] : [ error(:no_change) ]
  end

  def changed?
    @current_level != @target_level || @current_ascension_rank != @target_ascension_rank
  end

  def level_range_errors
    { "Current" => @current_level, "Target" => @target_level }
      .reject { |_label, level| level.between?(1, 90) }
      .map { |label, level| error(:level_range, label: label, level: level) }
  end

  def downgrade_errors
    errors = []
    errors << error(:level_downgrade, target: @target_level, current: @current_level) if @target_level < @current_level
    errors << error(:rank_downgrade, target: @target_ascension_rank, current: @current_ascension_rank) if @target_ascension_rank < @current_ascension_rank
    errors
  end

  def level_cap_errors
    [ [ "Current", @current_level, @current_ascension_rank ], [ "Target", @target_level, @target_ascension_rank ] ]
      .filter_map { |label, level, rank| level_cap_error(label, level, rank) }
  end

  def level_cap_error(label, level, rank)
    max = ASCENSION_LEVEL_CAPS[rank]
    min = ASCENSION_LEVEL_CAPS[rank - 1] || 0

    if max.nil?
      error(:unknown_rank, label: label, level: level, rank: rank)
    elsif level > max
      error(:above_cap, label: label, level: level, rank: rank, max: max)
    elsif rank.positive? && level < min
      error(:below_rank, label: label, level: level, rank: rank, min: min)
    end
  end

  def error(key, **values)
    format(self.class::ERRORS.fetch(key), values)
  end

  def add_all_costs
    add_leveling_costs
    add_costs(ascension_costs.where(ascension_rank: (@current_ascension_rank + 1)..@target_ascension_rank))
  end

  # EXP is counted in the rarity 2 item (Basic Resonance Potion or Basic Energy Core),
  # rounded up so a plan never comes up short.
  def add_leveling_costs
    exp_required = 0

    level_costs.where(level: (@current_level + 1)..@target_level).each do |cost|
      exp_required += cost.exp_required
      @materials_totals[shell_credit_id] += cost.credit_cost
    end

    @materials_totals[exp_item.id] += exp_required.ceildiv(exp_item.exp_value) if exp_required.positive?
  end

  def add_costs(costs)
    costs.each { |cost| add_cost(cost) }
  end

  def add_cost(cost, type: cost.material_type)
    material_id = material_id_for(type, cost.rarity)
    return report_missing_material("No material for #{@subject.name}: #{type} rarity #{cost.rarity}") unless material_id

    @materials_totals[material_id] += cost.quantity
  end

  def material_id_for(type, rarity)
    return shell_credit_id if type == "credit"

    maps = type == "forgery_drop" ? @forgery_materials : @subject_materials.select { |map| map.material_type == type }
    maps.find { |map| map.rarity == rarity }&.material_id
  end

  def shell_credit_id
    @shell_credit_id ||= Material.find_by!(name: "Shell Credit").id
  end
end
