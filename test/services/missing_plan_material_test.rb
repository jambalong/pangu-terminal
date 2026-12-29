require "test_helper"

# A cost with no matching material must never disappear quietly: the plan would
# look complete while asking for too little.
class MissingPlanMaterialTest < ActiveSupport::TestCase
  setup do
    @anna = Resonator.find_by!(name: "Anna")
    @kumokiri = Weapon.find_by!(name: "Kumokiri")
  end

  test "every Resonator and weapon can be planned to the maximum" do
    Resonator.find_each { |resonator| assert plan_for(resonator).any?, resonator.name }
    Weapon.find_each { |weapon| assert plan_for(weapon).any?, weapon.name }
  end

  test "a Resonator cost with no mapping raises outside production" do
    ResonatorMaterialMap.where(resonator: @anna, material_type: "boss_drop").delete_all

    error = assert_raises(ActiveSupport::ErrorReporter::UnexpectedError) { plan_for(@anna) }
    assert_match(/Anna.*boss_drop/, error.message)
  end

  test "a forgery cost with no mapping raises for Resonators and weapons" do
    WeaponTypeMaterial.where(rarity: 2).delete_all

    [ @anna, @kumokiri ].each do |subject|
      error = assert_raises(ActiveSupport::ErrorReporter::UnexpectedError) { plan_for(subject) }
      assert_match(/#{subject.name}.*forgery_drop.*rarity 2/, error.message)
    end
  end

  test "a partly mapped skill drop set raises instead of using the ascension drop" do
    rover = Resonator.find_by!(name: "Rover-Aero")
    ResonatorMaterialMap.where(resonator: rover, material_type: "skill_enemy_drop", rarity: 2).delete_all

    error = assert_raises(ActiveSupport::ErrorReporter::UnexpectedError) { plan_for(rover) }
    assert_match(/Rover-Aero: skill_enemy_drop rarity 2/, error.message)
  end

  test "production logs the missing material and still returns the rest of the plan" do
    WeaponMaterialMap.where(weapon: @kumokiri, rarity: 3).delete_all
    log = StringIO.new

    result = with_production_error_reporting(log) { plan_for(@kumokiri) }

    assert_includes result.keys, Material.find_by!(name: "Shell Credit").id
    assert_equal 1, log.string.scan("No material for Kumokiri: enemy_drop rarity 3").size
  end

  private

  def plan_for(subject)
    PlanForm.new(subject_type: subject.class.name, subject_id: subject.id).plan_data[:output]
  end

  def with_production_error_reporting(log)
    debug_mode, logger = Rails.error.debug_mode, Rails.logger
    Rails.error.debug_mode = false
    Rails.logger = ActiveSupport::Logger.new(log)
    yield
  ensure
    Rails.error.debug_mode = debug_mode
    Rails.logger = logger
  end
end
