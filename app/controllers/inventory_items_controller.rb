class InventoryItemsController < ApplicationController
  include PlanLoading

  before_action -> { params.delete(:plan_id) unless params[:plan_id].is_a?(String) }
  before_action :set_inventory_item, only: [ :edit, :update ]

  def index
    load_inventory
    @categories = Material.ordered_categories
    @nothing_owned = !current_player.owns_anything?
    @inventory_items = filtered(@all_inventory_items).sort_by { |item| item.material.sort_key }
  end

  def edit
    render layout: false
  end

  def update
    if save_quantity
      load_inventory
      @changed_items = @all_inventory_items.select { |item| counted_together?(item.material, @inventory_item.material) }

      respond_to do |format|
        format.turbo_stream
        format.html { redirect_to inventory_items_path }
      end
    else
      respond_to do |format|
        format.turbo_stream { render turbo_stream: turbo_stream.replace("modal", template: "inventory_items/edit") }
        format.html { redirect_to inventory_items_path, alert: @inventory_item.errors.full_messages.to_sentence }
      end
    end
  end

  private

  def set_inventory_item
    material = Material.all.find { |candidate| candidate.snake_case_name == params[:id] }
    raise ActiveRecord::RecordNotFound unless material

    @inventory_item = current_player.inventory_item_or_new(material)
  end

  # Written as an upsert, so two first saves of one material cannot collide.
  def save_quantity
    @inventory_item.assign_attributes(params.expect(inventory_item: [ :quantity ]))
    @inventory_item.validate
    return false if @inventory_item.errors[:quantity].any?

    current_player.save_inventory(@inventory_item.material_id => @inventory_item.quantity)
    @inventory_item = current_player.inventory_item_or_new(@inventory_item.material)
  end

  # Crafting links the tiers of a set, and EXP items of one type share the same need,
  # so a new quantity can change the numbers on those cards too.
  def counted_together?(material, changed)
    return true if material == changed
    return material.material_type == changed.material_type if changed.exp_value.positive?

    changed.item_group_id.present? && material.item_group_id == changed.item_group_id
  end

  # Everything the player owns, set against the chosen plan or else all their plans.
  def load_inventory
    @all_inventory_items = current_player.full_inventory
    @plans = load_current_plans
    @selected_plan = @plans.find_by(id: params[:plan_id]) if params[:plan_id].present?
    @needed = Plan.fetch_materials_summary(@selected_plan ? [ @selected_plan ] : @plans)

    owned = @all_inventory_items.to_h { |item| [ item.material_id, item.quantity ] }
    @synthesis_result = SynthesisService.new(owned, @needed).reconcile
  end

  def filtered(items)
    if params[:query].present?
      query = params[:query].to_s.downcase
      items = items.select { |item| item.name.downcase.include?(query) }
    end
    items = items.select { |item| item.category == params[:category] } if params[:category].present?
    return items unless @selected_plan

    # EXP items of any rarity can cover the plan's EXP.
    exp_type = Plan::EXP_POTION_TYPE_MAP[@selected_plan.subject_type]
    items.select { |item| @needed.key?(item.material_id) || item.material_type == exp_type }
  end
end
