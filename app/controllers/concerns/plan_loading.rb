module PlanLoading
  private

  def load_current_plans
    current_player.plans.preload(:subject).by_priority
  end

  def load_plans_and_materials
    @plans = load_current_plans
    @materials_summary = Plan.fetch_materials_summary(@plans)
    @materials_lookup = Material.index_by_ids(@materials_summary.keys)
  end

  # After a plan changed: the new list and totals, with the dialog closed.
  def render_changed_plans(message, redirect_notice: message)
    load_plans_and_materials
    flash.now[:notice] = message

    respond_to do |format|
      format.turbo_stream { render "plans/changed" }
      format.html { redirect_to plans_path, notice: redirect_notice }
    end
  end
end
