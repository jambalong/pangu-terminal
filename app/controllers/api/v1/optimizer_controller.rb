module Api
  module V1
    # The same services as the web OptimizersController, so both give the same numbers.
    class OptimizerController < Api::V1::BaseController
      def show
        return render_invalid("plan_ids must be a list of plan ids, such as 12,15") unless valid_plan_ids?
        return render_invalid("waveplate_bank must be an integer between 0 and #{WaveplateTimeline::CAP}") unless waveplate_bank&.between?(0, WaveplateTimeline::CAP)

        plans = requested_plans
        return render_invalid("SOL3 Phase not set. Use PATCH /api/v1/profile to set it.") if @current_user.sol3_phase.nil?

        optimizer = OptimizerService.call(user: @current_user, plans: plans)
        timeline = WaveplateTimeline.call(total: optimizer[:totals][:total_wp], banked: waveplate_bank, weekly_runs: optimizer[:weekly_runs])

        render json: OptimizerSerializer.new(plans: plans, sol3_phase: @current_user.sol3_phase, optimizer: optimizer, timeline: timeline).to_h
      end

      private

      def render_invalid(message)
        render json: { error: message }, status: :unprocessable_entity
      end

      def valid_plan_ids?
        !params.key?(:plan_ids) || (plan_ids.present? && plan_ids.none?(&:nil?))
      end

      # "12,15" or a list; an entry that is not a whole number is nil.
      def plan_ids
        list = params[:plan_ids].is_a?(String) ? params[:plan_ids].split(",", -1) : params[:plan_ids]
        list.map { |id| whole_number(id) }.uniq if list.is_a?(Array)
      end

      # Every plan, or the chosen ones; an id that is not the user's is a 404.
      def requested_plans
        plans = @current_user.plans.preload(:subject).by_priority
        return plans.to_a unless params.key?(:plan_ids)

        chosen = plans.where(id: plan_ids).to_a
        raise ActiveRecord::RecordNotFound if chosen.size < plan_ids.size

        chosen
      end

      def waveplate_bank
        params.key?(:waveplate_bank) ? whole_number(params[:waveplate_bank]) : 0
      end
    end
  end
end
