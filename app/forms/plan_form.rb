class PlanForm
  include ActiveModel::Model
  include ActiveModel::Attributes

  SKILLS = %w[basic_attack resonance_skill forte_circuit resonance_liberation intro_skill].freeze
  NODES = SKILLS.flat_map { |skill| [ "#{skill}_node_1", "#{skill}_node_2" ] }.freeze
  LEVELS = %w[current_level target_level current_ascension_rank target_ascension_rank].freeze

  attribute :id, :integer
  attribute :subject_type, :string
  attribute :subject_id, :integer
  attribute :subject_name, :string
  attribute :current_level, :integer, default: 1
  attribute :target_level, :integer, default: 90
  attribute :current_ascension_rank, :integer, default: 0
  attribute :target_ascension_rank, :integer, default: 6

  SKILLS.each do |skill|
    attribute "#{skill}_current", :integer, default: 1
    attribute "#{skill}_target", :integer, default: 10
    attribute "#{skill}_node_1", :integer, default: 1
    attribute "#{skill}_node_2", :integer, default: 1
  end

  # Every attribute the planner form may submit; PlansController permits exactly these.
  # The API reports bad fields in this order.
  def self.permitted_params
    skill_fields = SKILLS.flat_map { |skill| %w[current target node_1 node_2].map { |field| "#{skill}_#{field}" } }
    [ "id", "subject_type", "subject_id", *LEVELS, *skill_fields ].map(&:to_sym)
  end

  def self.model_name
    ActiveModel::Name.new(self, nil, "Plan")
  end

  # The form for a stored plan. Missing levels are left blank; missing skills and
  # nodes get the defaults.
  def self.from_plan(plan)
    input = plan.plan_data&.dig("input") || {}
    attributes = { id: plan.id, subject_type: plan.subject_type, subject_id: plan.subject_id }
    attributes.merge!(LEVELS.index_with { |field| input[field] })

    if plan.subject_type == "Resonator"
      %w[current target].each do |state|
        input["#{state}_skill_levels"]&.each { |skill, level| attributes["#{skill}_#{state}"] = level }
      end
      attributes.merge!(input["forte_node_upgrades"] || {})
    end

    new(attributes)
  end

  def persisted?
    id.present?
  end

  def save(user, guest_token, existing_plan = nil)
    plan = existing_plan || Plan.new(user: user, guest_token: guest_token)
    plan.assign_attributes(subject_type: subject_type, subject_id: subject_id, plan_data: plan_data)
    return plan if plan.save

    errors.merge!(plan.errors)
    false
  end

  # Runs the planner for the current attributes. Single source of truth for the
  # shape stored in plans.plan_data; used by #save and by PlanRecomputer.
  def plan_data
    fill_blanks_with_defaults

    subject = subject_type.constantize.find(subject_id)
    levels = LEVELS.to_h { |field| [ field.to_sym, public_send(field) ] }

    if subject_type == "Resonator"
      levels.merge!(skills_and_nodes)
      output = ResonatorAscensionPlanner.call(resonator: subject, **levels)
    else
      output = WeaponAscensionPlanner.call(weapon: subject, **levels)
    end

    { input: { subject_name: subject.name, **levels }, output: output }
  end

  private

  def fill_blanks_with_defaults
    self.class.new.attributes.compact.each do |name, default|
      public_send("#{name}=", default) if public_send(name).nil?
    end
  end

  def skills_and_nodes
    {
      current_skill_levels: SKILLS.to_h { |skill| [ skill.to_sym, public_send("#{skill}_current") ] },
      target_skill_levels: SKILLS.to_h { |skill| [ skill.to_sym, public_send("#{skill}_target") ] },
      forte_node_upgrades: NODES.to_h { |node| [ node.to_sym, public_send(node) ] }
    }
  end
end
