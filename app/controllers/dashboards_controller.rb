class DashboardsController < ApplicationController
  def show
    @recent_plans = current_player.plans.preload(:subject).order(created_at: :desc).limit(2).to_a
    @materials_lookup = Material.index_by_ids(Plan.fetch_materials_summary(@recent_plans).keys)
    @onboarding = OnboardingChecklist.call(user: current_player)
  end
end
