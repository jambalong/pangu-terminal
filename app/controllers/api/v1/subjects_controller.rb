module Api
  module V1
    class SubjectsController < Api::V1::BaseController
      # Same field names as POST /plans, so an entry can be sent back as it is.
      def index
        subjects = Plan::VALID_SUBJECT_TYPES.flat_map do |type|
          type.constantize.order(:name).pluck(:name).map { |name| { subject_type: type, subject_name: name } }
        end

        render json: subjects
      end
    end
  end
end
