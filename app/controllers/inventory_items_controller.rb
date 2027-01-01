class InventoryItemsController < ApplicationController
  include PlanLoading

  before_action -> { params.delete(:plan_id) unless params[:plan_id].is_a?(String) }
  before_action :load_inventory_and_plans, only: [ :index ]
  before_action :set_inventory_item, only: [ :edit, :update ]

  def index
    @selected_plan = @plans.find_by(id: params[:plan_id]) if params[:plan_id].present?
    @categories = Material.ordered_categories
    @nothing_owned = !current_player.owns_anything?
    apply_filters
    apply_plan_filter
    compute_synthesis_data
  end

  def edit
    render layout: false
  end

  def update
    if save_quantity
      load_inventory_and_plans

      @selected_plan = @plans.find_by(id: params[:plan_id]) if params[:plan_id].present?
      compute_synthesis_data

      group_id = @inventory_item.material.item_group_id
      @related_items = @all_inventory_items.select { |item| item.material.item_group_id == group_id }

      respond_to do |format|
        format.turbo_stream
        format.html { redirect_to inventory_items_path }
      end
    else
      respond_to do |format|
        format.turbo_stream {
          render turbo_stream: turbo_stream.replace(
            "modal",
            template: "inventory_items/edit"
          )
        }
        format.html do
          redirect_to inventory_items_path, alert: @inventory_item.errors.full_messages.to_sentence
        end
      end
    end
  end

  private

  # Written as an upsert, so two first saves of one material cannot collide.
  def save_quantity
    @inventory_item.assign_attributes(inventory_item_params)
    @inventory_item.validate
    return false if @inventory_item.errors[:quantity].any?

    current_player.save_inventory(@inventory_item.material_id => @inventory_item.quantity)
    @inventory_item = current_player.inventory_item_or_new(@inventory_item.material)
  end

  def load_inventory_and_plans
    @all_inventory_items = current_player.full_inventory
    @inventory_items = @all_inventory_items
    @plans = load_current_plans
  end

  def apply_filters
    if params[:query].present?
      query = params[:query].to_s.downcase
      @inventory_items = @inventory_items.select { |item| item.name.downcase.include?(query) }
    end

    if params[:category].present?
      @inventory_items = @inventory_items.select { |item| item.category == params[:category] }
    end

    @inventory_items = @inventory_items.sort_by { |item| material_sort_key(item.material) }
  end

  def apply_plan_filter
    return unless @selected_plan.present?

    expected_exp_type = Plan::EXP_POTION_TYPE_MAP[@selected_plan.subject_type]
    requirements_hash = (@selected_plan.plan_data.dig("output") || {}).transform_keys(&:to_i)
    @inventory_items = @inventory_items.select do |i|
      # Keep if in plan requirements, OR if it's an relevant exp potion (any tier)
      requirements_hash[i.material_id].present? || i.material.material_type == expected_exp_type
    end
  end

  def compute_synthesis_data
    inventory_hash = @all_inventory_items.index_by(&:material_id).transform_values(&:quantity)

    if @selected_plan.present?
      requirements_hash = (@selected_plan.plan_data.dig("output") || {}).transform_keys(&:to_i)
    else
      requirements_hash = Plan.fetch_materials_summary(@plans)
    end

    @synthesis_result = SynthesisService.new(inventory_hash, requirements_hash).reconcile
  end

  def set_inventory_item
    material = Material.all.find { |candidate| candidate.snake_case_name == params[:id] }
    raise ActiveRecord::RecordNotFound unless material

    @inventory_item = current_player.inventory_item_or_new(material)
  end

  def material_sort_key(material)
    type_index = Material::MATERIAL_TYPE_ORDER.index(material.material_type) || 999
    [ type_index, material.id, material.rarity ]
  end

  def inventory_item_params
    params.expect(inventory_item: [ :quantity ])
  end
end
