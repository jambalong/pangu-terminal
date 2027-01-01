class OptimizersController < ApplicationController
  include PlanLoading

  before_action :authenticate_user!, only: :advise # the advisor calls a paid model
  before_action :load_plans
  before_action :apply_selection_params, only: [ :index, :select_plan ]
  before_action :load_selection
  before_action :load_waveplate_bank, only: [ :index, :select_plan, :finish_sooner ]

  def index
    @inventory_empty = inventory_empty?

    if @selected_plans.any? && params[:run] && sol3_phase_set?
      @results, @totals, @locked_count, weekly_runs = compute_optimizer_results
      @farming_priority = FarmingPriorityService.call(@results)
      @timeline = WaveplateTimeline.call(total: @totals[:total_wp], banked: @waveplate_bank, weekly_runs: weekly_runs)
      @breakdown = PlanPriorityBreakdown.call(user: current_player, plans: @selected_plans, banked: @waveplate_bank)
    end
  end

  def plans_modal
    render layout: false
  end

  def select_plan
    @inventory_empty = inventory_empty?
  end

  # Its own frame, because it runs the optimizer many times.
  def finish_sooner
    # It can answer long after it was asked. Sending the session cookie as it was
    # then could undo a newer plan selection or a sign-out.
    request.session_options[:skip] = true
    return head :no_content unless @selected_plans.any? && sol3_phase_set?

    key = FinishSooner.cache_key(user: current_player, plans: @selected_plans, banked: @waveplate_bank)
    html = Rails.cache.fetch(key, expires_in: 10.minutes) { render_finish_sooner }
    render body: html, content_type: "text/html"
  end

  def advise
    return head :no_content unless @selected_plans.any? && sol3_phase_set?

    status, advice = FarmingAdviceRequest.new(user: current_player, plans: @selected_plans).fetch

    render partial: "farming_advice", locals: { pending: status == :pending, advice: advice }
  end

  private

  def render_finish_sooner
    result = FinishSooner.call(user: current_player, plans: @selected_plans, banked: @waveplate_bank)
    render_to_string(partial: "finish_sooner", locals: result.merge(plan_count: @selected_plans.size))
  end

  # The view shows a "set your SOL3 phase" gate while it is nil; the optimizer
  # cannot estimate runs without it.
  def sol3_phase_set?
    current_player.sol3_phase.present?
  end

  def inventory_empty?
    !current_player.owns_anything?
  end

  def load_plans
    @plans = load_current_plans
  end

  # The selection lives in the session: every plan (so plans created later are
  # included), or a chosen set of plan ids. A single `plan_id` is still accepted.
  def apply_selection_params
    permitted = params.permit(:plan_id, :all, plan_ids: [])

    if permitted[:all].present?
      session[:optimizer_all] = true
      session.delete(:optimizer_plan_ids)
    elsif permitted[:plan_ids].present? || permitted[:plan_id].present?
      session[:optimizer_all] = false
      # Only the player's own plans are remembered.
      chosen = Array(permitted[:plan_ids].presence || permitted[:plan_id]).map(&:to_s)
      session[:optimizer_plan_ids] = @plans.ids.map(&:to_s) & chosen
    end
  end

  # Only the user's own plans can be selected; foreign or deleted ids are ignored.
  def load_selection
    @all_plans_selected = session[:optimizer_all].present? && @plans.any?
    ids = session[:optimizer_plan_ids].presence || Array(session[:optimizer_plan_id].presence)

    @selected_plans =
      if @all_plans_selected
        @plans.to_a
      elsif ids.present?
        @plans.where(id: ids).to_a
      else
        []
      end
  end

  # Waveplates the player has right now (optional); remembered for the session.
  def load_waveplate_bank
    session[:waveplate_bank] = params[:waveplate_bank].to_s.to_i.clamp(0, WaveplateTimeline::CAP) if params.key?(:waveplate_bank)
    @waveplate_bank = session[:waveplate_bank].to_i
  end

  def compute_optimizer_results
    optimizer = OptimizerService.call(user: current_player, plans: @selected_plans)
    optimizer.values_at(:results, :totals, :locked_count, :weekly_runs)
  end
end
