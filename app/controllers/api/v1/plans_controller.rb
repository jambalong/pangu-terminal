module Api
  module V1
    class PlansController < Api::V1::BaseController
      LEVEL_PARAMS = (PlanForm.permitted_params - %i[id subject_type subject_id]).freeze
      # Form-encoded requests can only send on/off as text.
      NODE_TEXT = { "true" => 1, "false" => 0 }.freeze

      # Keeps the body as sent, without the extra "plan" entry Rails adds to JSON.
      wrap_parameters false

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

      # Fields left out or blank keep their value. PlanForm recalculates the materials;
      # inventory is not touched.
      def update
        plan = @current_user.plans.find(params[:id])
        return render_errors([ "Send a JSON object of the fields to change." ]) if request.request_parameters.key?("_json")
        return render_errors([ "Send at least one field to change, as a JSON object with Content-Type: application/json." ]) if nothing_known?

        errors = []
        # The lock reloads the plan, so a change made meanwhile is kept and a deleted plan is a 404.
        plan.with_lock { errors = apply_changes(plan) }
        return render_errors(errors) if errors.any?

        materials_lookup = Material.index_by_ids(plan.plan_data["output"].keys.map(&:to_i))
        render json: PlanSerializer.new(plan, materials_lookup).to_h
      rescue ResonatorAscensionPlanner::ValidationError,
          WeaponAscensionPlanner::ValidationError => e
        render_errors(e.message.split("|"))
      end

      def destroy
        @current_user.plans.find(params[:id]).destroy!

        head :no_content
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

      def render_errors(errors)
        render json: { errors: errors }, status: :unprocessable_entity
      end

      # Saves the sent fields to the plan and returns what stopped it, if anything.
      def apply_changes(plan)
        errors = level_errors
        errors.unshift("The Resonator or weapon of a plan cannot change.") if other_subject?(plan)
        return errors if errors.any?

        form = PlanForm.from_plan(plan)
        form.assign_attributes(plan_params.slice(*LEVEL_PARAMS).to_h.reject { |_, value| value.to_s.blank? })
        form.save(@current_user, nil, plan) ? [] : form.errors.full_messages
      end

      # A body that names no field, so most likely it was not read as JSON. An empty body
      # or {} asks for no change.
      def nothing_known?
        return false if request.raw_post.blank?
        return false if request.content_mime_type&.symbol == :json && request.request_parameters.empty?

        [ :subject_type, :subject_name, *LEVEL_PARAMS ].none? { |name| params.key?(name) }
      end

      # Sending back the plan's own subject is not a change.
      def other_subject?(plan)
        { subject_type: plan.subject_type, subject_name: plan.subject.name }.any? do |name, current|
          value = params[name]
          !(value.nil? || (value.is_a?(String) && value.blank?) || value == current)
        end
      end

      def level_errors
        LEVEL_PARAMS.reject { |name| level_param?(name) }.map { |name| "#{name} must be a whole number." }
      end

      def param_errors
        errors = level_errors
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
