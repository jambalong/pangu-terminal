# app/controllers/api/v1/inventory_controller.rb
module Api
  module V1
    class InventoryController < BaseController
      MAX_QUANTITY = 2_000_000_000

      # Otherwise Rails adds an "inventory" entry to JSON bodies, which is not a material.
      wrap_parameters false

      def index
        render_inventory
      end

      # Sets the quantities of the named materials. All or nothing.
      def update
        body = request.request_parameters
        return render_errors([ "Send a JSON object of material keys and quantities, with Content-Type: application/json." ]) unless object_body?(body)
        return render_errors([ "Name at least one material to set." ]) if body.empty?

        materials = Material.all.index_by(&:snake_case_name)
        errors = body.filter_map { |key, value| quantity_error(materials, key, value) }
        return render_errors(errors) if errors.any?

        @current_user.save_inventory(body.to_h { |key, value| [ materials.fetch(key).id, whole_number(value) ] })
        render_inventory
      end

      private

      # Rails puts JSON that is not an object under "_json". An empty body has no type to check.
      def object_body?(body)
        return true if request.raw_post.blank?

        request.content_mime_type&.symbol == :json && !body.key?("_json")
      end

      def quantity_error(materials, key, value)
        return "#{key} is not a material key." unless materials.key?(key)

        "#{key} must be a whole number from 0 to #{MAX_QUANTITY}." unless whole_number(value)&.between?(0, MAX_QUANTITY)
      end

      def render_errors(errors)
        render json: { errors: errors }, status: :unprocessable_entity
      end

      def render_inventory
        inventory_map = @current_user.inventory_items.index_by(&:material_id)

        result = Material.all.each_with_object({}) do |material, hash|
          hash[material.snake_case_name] = inventory_map[material.id]&.quantity || 0
        end

        render json: result
      end
    end
  end
end
