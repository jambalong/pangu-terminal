module PlanLoading
  def load_current_plans
    current_player.plans.preload(:subject).by_priority
  end
end
