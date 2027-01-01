class PlansController < ApplicationController
  include PlanLoading

  SUBJECT_TYPES = {
    "Resonator" => Resonator,
    "Weapon" => Weapon
  }.freeze

  rescue_from ResonatorAscensionPlanner::ValidationError, WeaponAscensionPlanner::ValidationError do |error|
    render_form_with_errors(error.message.split("|"))
  end

  before_action :set_guest_token
  before_action :set_plan, only: [ :edit, :update, :destroy, :confirm_delete, :move ]

  def index
    load_plans_and_materials
  end

  # Step 1 picks Resonator or weapon, step 2 which one, step 3 the levels.
  def new
    @step = (params[:step] || 1).to_s.to_i
    @subject_type = params[:subject_type]
    return render_form_with_errors([ "Invalid subject class" ]) if @step.in?([ 2, 3 ]) && subject_class.nil?

    case @step
    when 2
      already_planned_ids = load_current_plans.subject_ids_for_type(@subject_type)
      @subject_list = subject_class.where.not(id: already_planned_ids).order(:name)
    when 3
      @subject = subject_class.find(params[:subject_id])
      @form = PlanForm.new(subject_type: @subject_type, subject_id: @subject.id)
    end

    render layout: false if turbo_frame_request?
  end

  def create
    @form = PlanForm.new(plan_params)
    @subject_type = @form.subject_type
    return render_form_with_errors([ "Invalid subject class" ]) if subject_class.nil?

    @subject = subject_class.find_by(id: @form.subject_id)
    return render_form_with_errors([ "The selected #{@subject_type} could not be found." ]) if @subject.nil?

    save_form("Plan created successfully.")
  end

  def edit
    @form = PlanForm.from_plan(@plan)
  end

  def update
    # A plan keeps its subject, whatever was sent.
    @form = PlanForm.new(plan_params.merge(subject_type: @plan.subject_type, subject_id: @plan.subject_id))
    save_form("Plan updated successfully.")
  end

  def confirm_delete
  end

  # Priority: move a plan one place up or down. Rendered as a stream so the
  # list, the live-region message and keyboard focus all update together.
  def move
    direction = params[:direction].to_s
    result = PlanReorderer.call(plans: load_current_plans, plan: @plan, direction: direction)
    load_plans_and_materials
    @focus = { plan_id: @plan.id, direction: direction }

    flash.now[:notice] = if result == :moved
      "Moved #{@plan.subject.name} #{direction}."
    else
      "#{@plan.subject.name} is already #{direction == "up" ? "first" : "last"}."
    end

    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to plans_path, notice: flash.now[:notice] }
    end
  end

  def destroy
    @plan.destroy
    render_changed_plans("Plan deleted successfully.", redirect_notice: "Plan deleted.")
  end

  private

  def set_plan
    @plan = load_current_plans.find(params[:id])
    @subject = @plan.subject
    @subject_type = @plan.subject_type
  end

  def subject_class
    SUBJECT_TYPES[@subject_type]
  end

  def save_form(message)
    if @form.save(current_user, @guest_token, @plan)
      render_changed_plans(message, redirect_notice: nil)
    else
      render_form_with_errors(@form.errors.full_messages)
    end
  end

  def render_form_with_errors(errors)
    respond_to do |format|
      format.turbo_stream do
        render turbo_stream: turbo_stream.update("plan-form-frame",
          partial: "plans/form",
          locals: { plan: @form || PlanForm.from_plan(Plan.new), subject: @subject, subject_type: @subject_type, errors: errors })
      end
      format.html { redirect_to plans_path, alert: errors.to_sentence.presence || "The plan could not be saved." }
    end
  end

  def plan_params
    params.expect(plan: PlanForm.permitted_params)
  end
end
