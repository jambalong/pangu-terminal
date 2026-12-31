require "test_helper"

class RunLogTest < ActiveSupport::TestCase
  setup do
    @guest = Guest.new(token: "run-log-guest", sol3_phase: "7")
    @garden = source("Garden of Salvation")
    @rider = source("Inferno Rider")
    @statue = source("Statue of the Crownless")
    @simulation = source("Simulation Training")
    @inert = material("Inert Metallic Drip")
    @shell = material("Shell Credit")
  end

  def source(name) = Source.find_by!(name: name)
  def material(name) = Material.find_by!(name: name)

  def log(place, user: @guest, **options)
    place = place.id.to_s if place.is_a?(Source)
    RunLog.new(user: user, place: place, **options)
  end

  def at_phase(phase) = Guest.new(token: @guest.token, sol3_phase: phase)
  def drops(log) = log.lines.map { |line| [ line.material.name, line.quantity ] }
  def owned(owner, material) = owner.inventory_items.find_by(material: material)&.quantity

  test "the averages of each kind of place, in order" do
    {
      @garden => [
        [ "Inert Metallic Drip", 6, 19 ], [ "Reactive Metallic Drip", 8, 24 ], [ "Polarized Metallic Drip", 2, 5 ],
        [ "Heterized Metallic Drip", 0, 1 ], [ "Shell Credit", 4000, 12_000 ]
      ],
      @rider => [
        [ "Rage Tacet Core", 4, 13 ], [ "Shell Credit", 9600, 28_800 ],
        [ "Advanced Resonance Potion", 4, 11 ], [ "Advanced Energy Core", 4, 11 ]
      ],
      @statue => [ [ "Dreamless Feather", 3, 9 ], [ "Shell Credit", 54_000, 162_000 ], [ "Advanced Energy Core", 8, 24 ] ]
    }.each do |place, rows|
      assert_equal rows.map { |name, one, _| [ name, one ] }, drops(log(place)), place.name
      assert_equal rows.map { |name, _, three| [ name, three ] }, drops(log(place, runs: "3")), place.name
    end
  end

  test "rounds once per material, half up" do
    fifty = drops(log(@rider, runs: "50")).to_h

    assert_equal 179, fifty["Advanced Resonance Potion"]
    assert_equal BigDecimal("19.2"), log(@garden, runs: "3").lines.first.average
  end

  test "a simulation reward gives only its own materials" do
    exp = log("#{@simulation.id}-resonator_exp")

    assert_equal "Simulation Training: Resonator EXP", exp.name
    assert_equal [ [ "Advanced Resonance Potion", 4 ], [ "Premium Resonance Potion", 2 ], [ "Shell Credit", 0 ] ], drops(exp)
    assert_nil exp.lines.last.average
    assert_equal [ [ "Advanced Resonance Potion", 20 ], [ "Premium Resonance Potion", 12 ], [ "Shell Credit", 0 ] ],
      drops(log("#{@simulation.id}-resonator_exp", runs: "5"))

    weapon = log("#{@simulation.id}-weapon_exp").lines.map { |line| line.material.material_type }
    assert_equal [ "weapon_exp", "credit" ], weapon.uniq

    assert_equal [ "Shell Credit" ], log("#{@simulation.id}-credit").lines.map { |line| line.material.name }
    assert_not_nil log("#{@simulation.id}-credit").lines.first.average
  end

  test "the SOL3 phase decides what drops" do
    assert_equal drops(log(@garden)), drops(log(@garden, user: at_phase("8")))
    assert_equal [ "Inert Metallic Drip", "Reactive Metallic Drip", "Shell Credit" ],
      log(@garden, user: at_phase("3")).lines.map { |line| line.material.name }
    assert_equal :no_drops, log(@garden, user: at_phase("2")).problem
    assert_equal :no_phase, log(@garden, user: at_phase(nil)).problem
    assert_empty log(@garden, user: at_phase(nil)).lines
  end

  test "unknown places are refused" do
    [ "0", "", "abc", @simulation.id.to_s, "#{@garden.id}-credit", "#{@simulation.id}-nope", nil ].each do |place|
      assert_equal :unknown_place, log(place).problem, place.inspect
    end
  end

  test "runs are a whole number from 1 to 50" do
    assert_equal [ 1, 1 ], [ log(@garden, runs: nil).runs, log(@garden, runs: " ").runs ]
    assert_nil log(@garden, runs: "50").problem

    %w[0 51 -1 1.5 abc].each do |runs|
      bad = log(@garden, runs: runs)
      assert_equal :bad_runs, bad.problem, runs
      assert_not bad.valid?
      assert_equal [ "Runs must be a whole number from 1 to 50." ], bad.errors
    end
  end

  # Guards the seeded data: a rate without exactly one material would vanish from the preview.
  test "every drop rate has exactly one material" do
    Source.find_each do |place|
      DropRate::SOL3_PHASES.each do |phase|
        DropRate.averages([ place.id ], phase).each do |(_, type), rarities|
          scope = type.in?(FarmingRoute::SIMULATION_TYPES) ? Material.all : place.materials
          rarities.each_key do |rarity|
            assert_equal 1, scope.where(material_type: type, rarity: rarity).count, "#{place.name} #{type} #{rarity}"
          end

          next unless place.source_type == RunLog::SIMULATION

          lines = log("#{place.id}-#{type}", user: at_phase(phase.to_s)).lines
          assert_equal rarities.size + (type == "credit" ? 0 : 1), lines.size
        end
        next if place.source_type == RunLog::SIMULATION

        rates = DropRate.averages([ place.id ], phase).values.sum(&:size)
        assert_equal rates, log(place, user: at_phase(phase.to_s)).lines.size, "#{place.name} at #{phase}"
      end
    end
  end

  test "typed numbers replace the averages" do
    reactive = material("Reactive Metallic Drip")
    polarized = material("Polarized Metallic Drip")
    typed = log(@garden, got: { @inert.id.to_s => "1,200", reactive.id.to_s => "25k", polarized.id.to_s => " ", "0" => "9" })

    assert_equal [ 1200, 25_000, 0, 0, 4000 ], typed.lines.map(&:quantity)
    assert typed.valid?

    bad = log(@garden, got: { @inert.id.to_s => "lots" })
    assert_not bad.valid?
    assert_equal [ "Inert Metallic Drip: enter a whole number, such as 12, 1,200 or 25k." ], bad.errors
    assert_equal [ @inert.id ], bad.invalid_ids
    assert_equal "lots", bad.lines.first.quantity
  end

  test "adds to what is owned and nothing else" do
    other = Guest.new(token: "run-log-other")
    core = material("Basic Energy Core")
    @guest.save_inventory(@inert.id => 100, core.id => 7)
    other.save_inventory(@inert.id => 3)

    preview = log(@garden)

    assert_equal :added, log(@garden).apply!(preview.token)
    assert_equal 106, owned(@guest, @inert)
    assert_equal 8, owned(@guest, material("Reactive Metallic Drip"))
    assert_equal 4000, owned(@guest, @shell)
    assert_equal 0, owned(@guest, material("Heterized Metallic Drip")), "locked, with nothing to add"
    assert_equal 7, owned(@guest, core)
    assert_equal 3, owned(other, @inert)
  end

  test "works for an account" do
    user = User.create!(email: "run-log@example.com", password: "password123", sol3_phase: 7)
    user.save_inventory(@inert.id => 100)

    assert_equal :added, log(@garden, user: user).apply!(log(@garden, user: user).token)
    assert_equal 106, owned(user, @inert)
  end

  test "the same confirm twice adds once" do
    token = log(@garden).token

    assert_equal :added, log(@garden).apply!(token)
    assert_equal :stale, log(@garden).apply!(token)
    assert_equal 6, owned(@guest, @inert)
  end

  test "a quantity changed after the preview saves nothing" do
    token = log(@garden).token
    @guest.save_inventory(@shell.id => 5)

    assert_equal :stale, log(@garden).apply!(token)
    assert_equal 5, owned(@guest, @shell)
    assert_equal 1, @guest.inventory_items.count, "no rows are left behind"
  end

  test "nothing to add and too much are refused" do
    zeros = log(@garden).lines.to_h { |line| [ line.material.id.to_s, "0" ] }
    empty = log(@garden, got: zeros)

    assert_equal :invalid, empty.apply!(empty.token)
    assert_equal [ "Enter at least one quantity to add." ], empty.errors
    assert_equal 0, @guest.inventory_items.count

    @guest.save_inventory(@inert.id => QuantityParser::MAX)
    over = log(@garden)

    assert_equal :invalid, over.apply!(over.token)
    assert_equal [ "Inert Metallic Drip: that would take you over 2,000,000,000." ], over.errors
    assert_equal QuantityParser::MAX, owned(@guest, @inert)
  end

  test "the check is repeated on the numbers read under the lock" do
    pending = log(@garden)
    assert pending.valid? # reads the inventory while it is empty
    @guest.save_inventory(@inert.id => QuantityParser::MAX)

    assert_equal :invalid, pending.apply!(log(@garden).token)
    assert_equal [ "Inert Metallic Drip: that would take you over 2,000,000,000." ], pending.errors
    assert_equal 1, @guest.inventory_items.count
  end
end
