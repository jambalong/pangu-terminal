# "I leveled this up": moves a plan's current levels forward to what the player
# reached and takes the materials for that step out of their inventory.
#
#   level_up = PlanLevelUp.new(plan: plan, user: user, reached: { "level" => "60", ... })
#   level_up.valid?          # false fills level_up.errors
#   level_up.lines           # what the preview shows
#   level_up.apply!(token)   # :leveled_up, :finished or :stale
#
# `token` comes from the preview and covers the plan and the quantities it showed,
# so a double submit, or a confirm after either changed, is refused.
# Guests have no inventory: only their plan moves. A finished plan has nothing left
# to plan, so it is removed; the preview says so before it is confirmed.
class PlanLevelUp
  Line = Data.define(:material, :needed, :before, :after, :short)

  NODES = PlanForm::SKILLS.flat_map { |skill| [ "#{skill}_node_1", "#{skill}_node_2" ] }.freeze
  FIELDS = (%w[level ascension_rank] + PlanForm::SKILLS + NODES).freeze
  LEVEL_CAPS = ResonatorAscensionPlanner::ASCENSION_LEVEL_CAPS

  attr_reader :plan, :errors

  def initialize(plan:, user: nil, reached: {})
    @plan = plan
    @user = user
    @planned = PlanForm.from_plan(plan)
    @raw = reached.to_h.stringify_keys.slice(*FIELDS)
    @errors = []
  end

  # Fields with something left to do, in the order the form shows them.
  def levels
    @levels ||= (%w[level ascension_rank] + (resonator? ? PlanForm::SKILLS : [])).select do |field|
      target(field) > current(field)
    end
  end

  def nodes
    @nodes ||= resonator? ? NODES.select { |node| planned_value(node) == 1 } : []
  end

  def current(field)
    planned_value(PlanForm::SKILLS.include?(field) ? "#{field}_current" : "current_#{field}")
  end

  def target(field)
    planned_value(PlanForm::SKILLS.include?(field) ? "#{field}_target" : "target_#{field}")
  end

  # The value typed for a level (kept as typed when it is not a number), or its current level.
  def reached(field)
    raw = @raw[field].to_s.strip
    return current(field) if raw.empty? || levels.exclude?(field)

    Integer(raw, 10, exception: false) || raw
  end

  def node_done?(node)
    nodes.include?(node) && @raw[node].to_s == "1"
  end

  # Form values as given, for the confirm form and the Back link.
  def values
    levels.index_with { |field| reached(field) }.merge(nodes.index_with { |node| node_done?(node) ? 1 : 0 })
  end

  def all_targets
    levels.index_with { |field| target(field) }.merge(nodes.index_with { 1 })
  end

  def valid?
    @errors = []
    levels.each { |field| validate_range(field) }
    validate_rank_cap if @errors.empty?
    @errors << "Choose at least one level, rank, skill or node you reached." if @errors.empty? && nothing_reached?
    @errors.empty?
  end

  def finished?
    levels.all? { |field| reached(field) == target(field) } && nodes.all? { |node| node_done?(node) }
  end

  def tracks_inventory?
    @user.present?
  end

  def lines
    @lines ||= begin
      deduction = InventoryDeduction.call(owned: owned, needed: cost)
      materials = Material.where(id: deduction[:left].keys).index_by(&:id)

      deduction[:left].map do |id, after|
        Line.new(material: materials.fetch(id), needed: cost.fetch(id, 0), before: owned.fetch(id, 0),
                 after: after, short: deduction[:short].fetch(id, 0))
      end
    end
  end

  def short?
    lines.any? { |line| line.short.positive? }
  end

  def uses_exp?
    lines.any? { |line| line.material.material_type.in?(InventoryDeduction::EXP_TYPES) }
  end

  def token
    shown = lines.map { |line| [ line.material.id, line.needed, line.before, line.after ] }.sort
    Digest::SHA256.hexdigest([ plan.id, plan.plan_data, values, shown ].to_json)
  end

  def apply!(preview_token)
    plan.with_lock do
      fresh = self.class.new(plan: plan, user: @user, reached: @raw)
      fresh.send(:lock_inventory)
      next :stale unless fresh.valid? && ActiveSupport::SecurityUtils.secure_compare(fresh.token, preview_token.to_s)

      fresh.send(:save!)
    end
  end

  private

  def resonator?
    plan.subject_type == "Resonator"
  end

  def planned_value(attribute)
    value = @planned.public_send(attribute)
    value.nil? ? PlanForm.new.public_send(attribute) : value
  end

  def validate_range(field)
    value = reached(field)
    return if value.is_a?(Integer) && value.between?(current(field), target(field))

    @errors << "#{field.humanize.titleize} must be a whole number from #{current(field)} to #{target(field)}."
  end

  def validate_rank_cap
    level, rank = reached("level"), reached("ascension_rank")

    if level > LEVEL_CAPS.fetch(rank)
      @errors << "At rank #{rank} the highest level is #{LEVEL_CAPS.fetch(rank)}. Raise the rank or lower the level."
    elsif rank.positive? && level < LEVEL_CAPS.fetch(rank - 1)
      @errors << "Rank #{rank} needs at least level #{LEVEL_CAPS.fetch(rank - 1)}."
    end
  end

  def nothing_reached?
    levels.all? { |field| reached(field) == current(field) } && nodes.none? { |node| node_done?(node) }
  end

  # The planner run from the current levels to the reached ones.
  def cost
    @cost ||= form(from: method(:current), to: method(:reached), nodes_wanted: ->(node) { node_done?(node) })
              .plan_data[:output].transform_keys(&:to_i)
  end

  # The same plan with the reached levels as its new starting point.
  def remaining_plan_data
    form(from: method(:reached), to: method(:target), nodes_wanted: ->(node) { nodes.include?(node) && !node_done?(node) })
      .plan_data
  end

  def form(from:, to:, nodes_wanted:)
    attributes = { subject_type: plan.subject_type, subject_id: plan.subject_id }
    %w[level ascension_rank].each do |field|
      attributes["current_#{field}"] = from.call(field)
      attributes["target_#{field}"] = to.call(field)
    end
    PlanForm::SKILLS.each do |skill|
      attributes["#{skill}_current"] = from.call(skill)
      attributes["#{skill}_target"] = to.call(skill)
    end
    NODES.each { |node| attributes[node] = nodes_wanted.call(node) ? 1 : 0 }
    PlanForm.new(attributes)
  end

  def owned
    @owned ||= @user ? @user.inventory_items.pluck(:material_id, :quantity).to_h : {}
  end

  # Holds the rows until the transaction ends, so an edit saved at the same moment waits.
  def lock_inventory
    @owned = @user.inventory_items.order(:id).lock.pluck(:material_id, :quantity).to_h if @user
  end

  def save!
    save_inventory if tracks_inventory?

    if finished?
      plan.destroy!
      :finished
    else
      plan.update!(plan_data: remaining_plan_data)
      :leveled_up
    end
  end

  def save_inventory
    changed = lines.select { |line| line.after != line.before }
    return if changed.empty?

    InventoryItem.upsert_all(
      changed.map { |line| { user_id: @user.id, material_id: line.material.id, quantity: line.after } },
      unique_by: [ :user_id, :material_id ]
    )
  end
end
