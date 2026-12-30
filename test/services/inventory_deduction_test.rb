require "test_helper"

class InventoryDeductionTest < ActiveSupport::TestCase
  setup do
    group = Material.where(material_type: "forgery_drop").where.not(item_group_id: nil).first.item_group_id
    @t2, @t3, @t4, @t5 = Material.where(item_group_id: group).order(:rarity).to_a
    @basic, @medium, @advanced, @premium = Material.where(material_type: "resonator_exp").order(:rarity).to_a
    @credit = Material.find_by!(name: "Shell Credit")
  end

  def deduct(owned, needed)
    InventoryDeduction.call(owned: owned.transform_keys(&:id), needed: needed.transform_keys(&:id))
  end

  test "takes what is needed and leaves the rest" do
    result = deduct({ @credit => 5000 }, { @credit => 1200 })

    assert_equal({ @credit.id => 3800 }, result[:left])
    assert_empty result[:short]
  end

  test "stops at zero and says how much was short" do
    result = deduct({ @credit => 100 }, { @credit => 1200 })

    assert_equal 0, result[:left][@credit.id]
    assert_equal 1100, result[:short][@credit.id]
  end

  test "crafts a missing tier 3:1 from spares, down several tiers" do
    # 1 of tier 4 needs 3 of tier 3: one owned, two crafted from 6 of tier 2.
    result = deduct({ @t2 => 10, @t3 => 1 }, { @t4 => 1 })

    assert_equal({ @t4.id => 0, @t3.id => 0, @t2.id => 4 }, result[:left])
    assert_empty result[:short]
  end

  test "a lower tier's own need comes before crafting with it" do
    result = deduct({ @t2 => 5 }, { @t2 => 4, @t3 => 1 })

    assert_equal 1, result[:left][@t2.id]
    assert_equal({ @t3.id => 1 }, result[:short])
  end

  test "crafts as many as the spares allow and keeps the remainder" do
    result = deduct({ @t4 => 7 }, { @t5 => 5 })

    assert_equal 1, result[:left][@t4.id]
    assert_equal({ @t5.id => 3 }, result[:short])
  end

  test "never crafts downwards" do
    result = deduct({ @t5 => 9 }, { @t4 => 1 })

    assert_equal({ @t4.id => 0 }, result[:left])
    assert_equal({ @t4.id => 1 }, result[:short])
  end

  test "uses the smallest EXP items first" do
    result = deduct({ @basic => 2, @medium => 5, @premium => 1 }, { @basic => 8 })

    assert_equal 0, result[:left][@basic.id]
    assert_equal 3, result[:left][@medium.id]
    assert_nil result[:left][@premium.id]
  end

  test "gives back small EXP items a bigger one made unnecessary" do
    # 20,000 EXP is needed: the premium item covers it alone.
    result = deduct({ @basic => 5, @premium => 1 }, { @basic => 20 })

    assert_equal 5, result[:left][@basic.id]
    assert_equal 0, result[:left][@premium.id]
  end

  test "reports missing EXP in the rarity 2 item" do
    result = deduct({ @medium => 1 }, { @basic => 5 })

    assert_equal({ @basic.id => 2 }, result[:short])
    assert_equal 0, result[:left][@medium.id]
  end

  test "random inventories: nothing goes negative and value is conserved" do
    random = Random.new(7)
    tiers = [ @t2, @t3, @t4, @t5 ]

    300.times do
      owned = tiers.index_with { random.rand(0..30) }
      needed = tiers.index_with { random.rand(0..12) }
      result = deduct(owned, needed)
      worth = ->(counts) { tiers.each_with_index.sum { |m, i| counts.fetch(m.id, 0) * 3**i } }
      before = owned.transform_keys(&:id)
      spent = worth.call(needed.transform_keys(&:id)) - worth.call(result[:short])

      assert result[:left].values.all? { |quantity| quantity >= 0 }
      assert_equal worth.call(before) - spent, worth.call(before.merge(result[:left]))
    end
  end
end
