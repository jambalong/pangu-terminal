module GameData
  # Compares the database with the game client data. Read-only.
  #
  # Returns { missing: {resonators:, weapons:, materials:}, mismatches: [..], known: [..], extra: [..], checked: {..} }.
  # Costs are compared as full 1-to-max totals from the app's own planners, so a
  # wrong or missing mapping, region or cost table shows up as a difference.
  class Audit < ApplicationService
    SKILLS = %i[basic_attack resonance_skill forte_circuit resonance_liberation intro_skill].freeze

    def initialize(client: EncoreClient.new, ignore: EncoreClient.config["ignore"])
      @client = client
      @ignore = Array(ignore)
    end

    def call
      all = { resonators: @client.resonators, weapons: @client.weapons }
      resonators = all[:resonators].reject { |r| @ignore.include?(r.name) }
      weapons = all[:weapons].reject { |w| @ignore.include?(w.name) }
      items = @client.items.reject { |i| @ignore.include?(i.name) }

      {
        missing: {
          resonators: resonators.reject { |r| local_resonators.key?(r.name) },
          weapons: weapons.reject { |w| local_weapons.key?(w.name) },
          materials: items.reject { |i| local_materials.key?(i.name) }
        },
        mismatches: resonators.flat_map { |r| check_resonator(r) } + weapons.flat_map { |w| check_weapon(w) } +
          items.flat_map { |i| check_material(i) },
        known: all.values.flatten.map(&:name),
        extra: (local_resonators.keys - resonators.map(&:name)) + (local_weapons.keys - weapons.map(&:name)) +
          (farmed_materials - items.map(&:name)),
        checked: { resonators: resonators.size, weapons: weapons.size, materials: items.size }
      }
    end

    private

    def local_resonators = @local_resonators ||= Resonator.all.index_by(&:name)
    def local_weapons = @local_weapons ||= Weapon.all.index_by(&:name)
    def local_materials = @local_materials ||= Material.all.index_by(&:name)
    def farmed_materials = local_materials.values.select { |m| EncoreClient::MATERIAL_TYPES.value?(m.material_type) }.map(&:name)
    def names_by_id = @names_by_id ||= Material.pluck(:id, :name).to_h
    def exp_names = @exp_names ||= Material.where(material_type: %w[resonator_exp weapon_exp]).pluck(:name)

    def check_resonator(remote)
      local = local_resonators[remote.name] or return []
      stats = (local.forte_icons["stat_icons"] || {}).values.map { |path| File.basename(path, ".*") }

      compare(remote.name, rarity: [ local.rarity, remote.rarity ], element: [ local.element, remote.element ],
        weapon_type: [ local.weapon_type, remote.weapon_type ], stats: [ stats, remote.stats ]) +
        compare_costs(remote, resonator_totals(local))
    end

    def check_weapon(remote)
      local = local_weapons[remote.name] or return []

      compare(remote.name, rarity: [ local.rarity, remote.rarity ], weapon_type: [ local.weapon_type, remote.weapon_type ]) +
        compare_costs(remote, weapon_totals(local))
    end

    def check_material(remote)
      local = local_materials[remote.name] or return []

      compare(remote.name, rarity: [ local.rarity, remote.rarity ], material_type: [ local.material_type, remote.material_type ])
    end

    def compare(name, **fields)
      fields.filter_map do |field, (ours, theirs)|
        { name: name, field: field.to_s, ours: ours, game: theirs } unless ours == theirs
      end
    end

    def compare_costs(remote, ours)
      (ours.keys | remote.costs.keys).filter_map do |material|
        next if ours[material].to_i == remote.costs[material].to_i
        { name: remote.name, field: "cost: #{material}", ours: ours[material].to_i, game: remote.costs[material].to_i }
      end
    end

    # An unmapped material shows as a cost of 0 in the comparison, so nothing is raised.
    def planned_totals
      MissingMaterialReporting.collect { yield }.first
    end

    def resonator_totals(resonator)
      totals = planned_totals { ResonatorAscensionPlanner.call(
        resonator: resonator, current_level: 1, target_level: 90, current_ascension_rank: 0, target_ascension_rank: 6,
        current_skill_levels: SKILLS.index_with(1), target_skill_levels: SKILLS.index_with(10),
        forte_node_upgrades: ResonatorAscensionPlanner::FORTE_NODES_MAP.keys.index_with(1)
      ) }
      without_leveling(totals, ResonatorLevelCost.where(level: 2..90).sum(:credit_cost))
    end

    def weapon_totals(weapon)
      totals = planned_totals { WeaponAscensionPlanner.call(
        weapon: weapon, current_level: 1, target_level: 90, current_ascension_rank: 0, target_ascension_rank: 6
      ) }
      without_leveling(totals, WeaponLevelCost.where(level: 2..90, weapon_rarity: weapon.rarity).sum(:credit_cost))
    end

    # The game data lists ascension and skill costs only; leveling is a shared table.
    def without_leveling(totals, level_credits)
      named = totals.transform_keys { |id| names_by_id[id] }.except(*exp_names)
      named["Shell Credit"] -= level_credits
      named
    end
  end
end
