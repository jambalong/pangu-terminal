module Api
  module V1
    class BaseController < ActionController::API
      include ActionController::HttpAuthentication::Token::ControllerMethods
      include ParamLimits

      before_action :authenticate_api_key!
      skip_before_action :authenticate_api_key!, only: :handle_not_found

      rescue_from StandardError, with: :handle_server_error
      rescue_from ActiveRecord::RecordNotFound, with: :handle_not_found
      rescue_from ActionController::ParameterMissing, ActionController::BadRequest, with: :handle_bad_request
      rescue_from ActionDispatch::Http::Parameters::ParseError, with: :handle_malformed_json

      def handle_not_found
        render json: { error: "Record not found" }, status: :not_found
      end

      private

      # Rails reads the parameters before rescue_from applies, so a request it cannot
      # read (bad encoding, conflicting names, bad Content-Type) is answered here.
      def process_action(*)
        return handle_unreadable_params unless readable_param_names?

        super
      rescue ActionController::BadRequest, Rack::BadRequest # Rack's own: multipart limits
        handle_unreadable_params
      rescue ActionDispatch::Http::MimeNegotiation::InvalidType
        write_error(:not_acceptable, "Invalid Content-Type or Accept header")
      end

      def authenticate_api_key!
        api_key = nil
        begin
          authenticate_with_http_token do |token, _options|
            api_key = ApiKey.find_by(token: Digest::SHA256.hexdigest(token))
            api_key&.touch(:last_used_at)
            @current_user = api_key&.user
          end
        rescue ArgumentError # a header Rails cannot parse is no token
          return handle_unauthorized
        end

        return handle_unauthorized unless @current_user

        # Checked here, so a new endpoint is protected without extra code.
        handle_read_only_key unless api_key.can_write? || request.get? || request.head?
      end

      def handle_read_only_key
        render json: { error: "This API key is read only" }, status: :forbidden
      end

      def handle_unauthorized
        render json: { error: "Unauthorized" }, status: :unauthorized
      end

      def handle_bad_request(e)
        render json: { error: e.message }, status: :bad_request
      end

      # The parser's own message quotes the body, so it is not sent back.
      def handle_malformed_json
        render json: { error: "Request body is not valid JSON" }, status: :bad_request
      end

      def handle_unreadable_params
        write_error(:bad_request, "Invalid request parameters")
      end

      # Not `render`: it reads the same header or body again and fails again.
      def write_error(status, message)
        self.status = status
        self.content_type = "application/json"
        self.response_body = { error: message }.to_json
      end

      # Rails checks the encoding of values but not of names, and then fails on them.
      def readable_param_names?
        valid_names?(request.query_parameters) && valid_names?(request.request_parameters)
      rescue ActionDispatch::Http::Parameters::ParseError
        true # reported once an action needs the body
      end

      def valid_names?(value)
        case value
        when Hash then value.all? { |name, nested| name.to_s.valid_encoding? && valid_names?(nested) }
        when Array then value.all? { |nested| valid_names?(nested) }
        else true
        end
      end

      # 3, 3.0, "3" and "3.0" are 3; anything that is not a whole number ("3abc", 3.5, true, a list) is nil.
      def whole_number(value)
        case value
        when Integer then value
        when Float then value.to_i if value.finite? && value == value.floor
        when String then value.to_i if value.match?(/\A\s*[+-]?\d+(\.0+)?\s*\z/)
        end
      end

      def handle_server_error(e)
        Rails.logger.error("#{e.class}: #{e.message}\n#{e.backtrace&.first(10)&.join("\n")}")
        render json: { error: "Internal Server Error" }, status: :internal_server_error
      end
    end
  end
end
