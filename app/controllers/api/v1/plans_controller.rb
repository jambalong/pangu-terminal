module Api
  module V1
    class PlansController < Api::V1::BaseController
      LEVEL_PARAMS = (PlanForm.permitted_params - %i[id subject_type subject_id]).freeze
      # Form-encoded requests can only send on/off as text.
      NODE_TEXT = { "true" => 1, "false" => 0 }.freeze

      def index
        plans = @current_user.plans.includes(:subject)
        materials_summary = Plan.fetch_materials_summary(plans)
        materials_lookup = Material.index_by_ids(materials_summary.keys)

        render json: plans.map { |plan| PlanSerializer.new(plan, materials_lookup).to_h }
      end

      def show
        plan = @current_user.plans.find(params[:id])
        materials_lookup = Material.index_by_ids(plan.plan_data["output"].keys.map(&:to_i))

        render json: PlanSerializer.new(plan, materials_lookup).to_h
      end

      def create
        errors = param_errors
        return render json: { errors: errors }, status: :unprocessable_entity if errors.any?

        form = PlanForm.new(plan_params)
        subject = find_subject(form)

        return render json: { error: "Subject not found" }, status: :not_found if subject.nil?

        form.subject_id = subject.id
        plan = form.save(@current_user, nil)

        if plan
          materials_lookup = Material.index_by_ids(plan.plan_data.dig("output").keys.map(&:to_i))
          render json: PlanSerializer.new(plan, materials_lookup).to_h, status: :created
        else
          render json: { errors: form.errors.full_messages }, status: :unprocessable_entity
        end

      rescue ResonatorAscensionPlanner::ValidationError,
          WeaponAscensionPlanner::ValidationError => e
        render json: { errors: e.message.split("|") }, status: :unprocessable_entity
      end

      def reconciliation
        plan = @current_user.plans.find(params[:id])
        requirements = (plan.plan_data.dig("output") || {}).transform_keys(&:to_i)
        inventory = @current_user.inventory_items.index_by(&:material_id).transform_values(&:quantity)
        reconciliation = SynthesisService.new(inventory, requirements).reconcile
        materials_lookup = Material.index_by_ids(reconciliation.keys)

        render json: ReconciliationSerializer.new(reconciliation, materials_lookup).to_h
      end

      def waveplate_summary
        plan = @current_user.plans.find(params[:id])

        if @current_user.sol3_phase.nil?
          return render json: { error: "SOL3 Phase not set. Use PATCH /api/v1/profile to set it." }, status: :unprocessable_entity
        end

        inventory = @current_user.inventory_items.index_by(&:material_id).transform_values(&:quantity)
        result = WaveplateSummaryService.call(plan, @current_user.sol3_phase, inventory)

        render json: result
      end

      private

      def param_errors
        errors = LEVEL_PARAMS.reject { |name| level_param?(name) }.map { |name| "#{name} must be a whole number." }
        errors.unshift("subject_type must be #{Plan::VALID_SUBJECT_TYPES.join(" or ")}.") unless params[:subject_type].in?(Plan::VALID_SUBJECT_TYPES)
        errors
      end

      # Blank means the default. Forte nodes are on/off, so they may also be true or false.
      def level_param?(name)
        value = params[name]
        return true if value.nil? || (value.is_a?(String) && value.blank?)
        return true if node_param?(name) && value.in?([ true, false, *NODE_TEXT.keys ])

        whole_number(value).present?
      end

      def node_param?(name)
        name.to_s.include?("_node_")
      end

      # PostgreSQL cannot compare text that has a null byte, so no name matches it.
      def find_subject(form)
        return if form.subject_name.to_s.include?("\0")

        form.subject_type.constantize.find_by(name: form.subject_name)
      end

      def plan_params
        params.permit(:subject_type, :subject_name, *LEVEL_PARAMS).tap do |permitted|
          # PlanForm's integer cast reads "true" as 0.
          permitted.each_key { |name| permitted[name] = NODE_TEXT.fetch(permitted[name], permitted[name]) if node_param?(name) }
        end
      end
    end
  end
end
