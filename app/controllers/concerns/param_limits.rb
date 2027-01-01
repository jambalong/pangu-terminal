# Answers 400 to a value no form of ours sends: far longer than any field, or with a
# null byte, which PostgreSQL cannot store. Runs before anything converts a value.
module ParamLimits
  extend ActiveSupport::Concern

  MAX_BYTES = 2_000
  MAX_INTEGER_BITS = 64

  included do
    class_attribute :long_params, default: [] # names the action limits itself
    before_action :refuse_unusable_params
  end

  private

  def refuse_unusable_params
    raise ActionController::BadRequest, "Invalid request parameters" if unusable?(params.to_unsafe_h.except(*long_params))
  end

  def unusable?(value)
    case value
    when Hash then value.each_value.any? { |nested| unusable?(nested) }
    when Array then value.any? { |nested| unusable?(nested) }
    when String then value.bytesize > MAX_BYTES || value.include?("\0")
    when Integer then value.bit_length > MAX_INTEGER_BITS
    else false
    end
  end
end
