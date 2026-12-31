# "I leveled this up": choose the levels reached, preview what it spends, confirm.
# Plans are looked up through the owner's own list, so someone else's plan is a 404.
# A plan that is gone (or deleted while being confirmed) answers with the same 404
# dialog, so the answer says nothing about other people's plans.
class PlanLevelUpsController < ApplicationController
  include PlanLoading

  rescue_from ActiveRecord::RecordNotFound, with: :render_gone

  before_action :set_guest_token
  before_action :set_plan
  before_action :set_level_up

  # The form, or the preview once levels are chosen (`edit` goes back to the form).
  def show
    @preview = level_up_params.present? && params[:edit].blank? && @leveling.valid?
    render_dialog(@leveling.errors.any? ? :unprocessable_content : :ok)
  end

  def create
    name = @plan.subject.name

    case @leveling.apply!(params[:token])
    when :leveled_up then finish("Updated #{name} and your inventory.")
    when :finished then finish("#{name} is finished, so its plan was removed. Your inventory is updated.")
    else
      @plan.reload
      set_level_up
      @preview = @leveling.valid?
      @leveling.errors.clear # after a double submit they would only say that nothing is left to do
      @notice = "Your plan or inventory changed since this preview, so this confirm was not applied. If you had already confirmed once, that one is saved."
      render_dialog(:unprocessable_content)
    end
  end

  private

  def set_plan
    @plan = load_current_plans.find(params[:plan_id])
  end

  # Not @level_up: form helpers would take that for the model of the level_up scope.
  def set_level_up
    @leveling = PlanLevelUp.new(plan: @plan, user: current_player, reached: level_up_params)
  end

  def level_up_params
    raw = params[:level_up]
    raw.is_a?(ActionController::Parameters) ? raw.permit(*PlanLevelUp::FIELDS).to_h : {}
  end

  def render_dialog(status, template: :show)
    options = { formats: [ :html ], status: status }
    options[:layout] = false if turbo_frame_request?
    render template, **options
  end

  def render_gone
    render_dialog(:not_found, template: :gone)
  end

  def finish(message)
    @plans = load_current_plans
    @materials_summary = Plan.fetch_materials_summary(@plans)
    @materials_lookup = Material.index_by_ids(@materials_summary.keys)
    flash.now[:notice] = message

    respond_to do |format|
      format.turbo_stream { render "plans/update" }
      format.html { redirect_to plans_path, notice: message }
    end
  end
end
