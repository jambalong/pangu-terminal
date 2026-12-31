require "test_helper"

class DropRateTest < ActiveSupport::TestCase
  test "averages uses the newest phase with data up to the given one" do
    source = Source.find_by!(name: "Garden of Salvation")
    key = [ source.id, "forgery_drop" ]
    at = ->(phase) { DropRate.averages([ source.id ], phase).fetch(key, {}) }

    assert_empty at.call(2)
    assert_equal BigDecimal("6.765"), at.call(3)[2]
    assert_equal at.call(7), at.call(8)
    assert_equal BigDecimal("6.4"), at.call(7)[2]
  end
end
