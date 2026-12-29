# Order:
# - Swords
# - Broadblades
# - Pistols
# - Gauntlets
# - Rectifiers
#   - 5-stars
#   - 4-stars

# ===============================================
# 02. WEAPONS
# ===============================================
puts "  --> Creating Weapons..."

WEAPON_DATA = {
  "Sword" => {
    5 => [
      "Azure Oath",
      "Blazing Brilliance",
      "Bloodpact's Pledge",
      "Defier's Thorn",
      "Emerald of Genesis",
      "Emerald Sentence",
      "Everbright Polestar",
      "Frostburn",
      "Glint of Clouds",
      "Laser Shearer",
      "Red Spring",
      "Unflickering Valor",
      "Unspoken Rue"
    ],
    4 => [
      "Commando of Conviction",
      "Endless Collapse",
      "Fables of Wisdom",
      "Feather Edge",
      "Lumingloss",
      "Lunar Cutter",
      "Overture",
      "Somnoire Anchor",
      "Sword#18"
    ]
  },

  "Broadblade" => {
    5 => [
      "Ages of Harvest",
      "Kumokiri",
      "Lustrous Razor",
      "Radiance Cleaver",
      "Starfield Calibrator",
      "Thousandfold Deliverance",
      "Thunderflare Dominion",
      "Verdant Summit",
      "Wildfire Mark"
    ],
    4 => [
      "Aureate Zenith",
      "Autumntrace",
      "Broadblade#41",
      "Dauntless Evernight",
      "Discord",
      "Helios Cleaver",
      "Meditations on Mercy",
      "Old Fang",
      "Waning Redshift"
    ]
  },

  "Pistols" => {
    5 => [
      "Lullaby",
      "Lux & Umbra",
      "Meow",
      "Phasic Homogenizer",
      "Skull Thrasher",
      "Spectral Trigger",
      "Spectrum Blaster",
      "Static Mist",
      "The Last Dance",
      "Woodland Aria"
    ],
    4 => [
      "Cadenza",
      "Novaburst",
      "Pistols#26",
      "Relativistic Jet",
      "Romance in Farewell",
      "Solar Flame",
      "Thunderbolt",
      "Undying Flame"
    ]
  },

  "Gauntlets" => {
    5 => [
      "Abyss Surges",
      "Blazing Justice",
      "Daybreaker's Spine",
      "Moongazer's Sigil",
      "Pulsation Bracer",
      "Solsworn Ciphers",
      "Tragicomedy",
      "Verity's Handle"
    ],
    4 => [
      "Aether Strike",
      "Amity Accord",
      "Celestial Spiral",
      "Gauntlets#21D",
      "Hollow Mirage",
      "Legend of Drunken Hero",
      "Marcato",
      "Stonard"
    ]
  },

  "Rectifier" => {
    5 => [
      "Blooming Jadehaven",
      "Boson Astrolabe",
      "Cosmic Ripples",
      "Firstlight's Herald",
      "Forged Dwarf Star",
      "Freeze Frame",
      "Lethean Elegy",
      "Luminous Hymn",
      "Nightmare's Desire",
      "Rime-Draped Sprouts",
      "Stellar Symphony",
      "Stringmaster",
      "Whispers of Sirens"
    ],
    4 => [
      "Augment",
      "Call of the Abyss",
      "Comet Flare",
      "Fusion Accretion",
      "Jinzhou Keeper",
      "Ocean's Gift",
      "Radiant Dawn",
      "Rectifier#25",
      "Variation",
      "Waltz in Masquerade"
    ]
  }
}.freeze

# Weapons that use the newer weapon-type (forgery) material sets: region "lahai_roi".
LAHAI_ROI_WEAPONS = [
  "Azure Oath",
  "Blooming Jadehaven",
  "Boson Astrolabe",
  "Daybreaker's Spine",
  "Everbright Polestar",
  "Firstlight's Herald",
  "Forged Dwarf Star",
  "Freeze Frame",
  "Frostburn",
  "Glint of Clouds",
  "Laser Shearer",
  "Lullaby",
  "Phasic Homogenizer",
  "Pulsation Bracer",
  "Radiance Cleaver",
  "Skull Thrasher",
  "Solsworn Ciphers",
  "Spectral Trigger",
  "Spectrum Blaster",
  "Starfield Calibrator",
  "Thousandfold Deliverance",
  "Unspoken Rue"
].freeze

# Weapons that use the New Federation material sets (4.0): region "sierra_buffalo".
SIERRA_BUFFALO_WEAPONS = [
  "Meow",
  "Nightmare's Desire",
  "Old Fang"
].freeze

WEAPON_REGIONS = {
  **LAHAI_ROI_WEAPONS.to_h { |name| [ name, "lahai_roi" ] },
  **SIERRA_BUFFALO_WEAPONS.to_h { |name| [ name, "sierra_buffalo" ] }
}.freeze

WEAPON_DATA.each do | weapon_type, rarities |
  rarities.each do | rarity, names |
    names.each do | name |
      filename = name.downcase
                    .gsub(/['"#&]/, '')
                    .strip
                    .gsub(/\s+/, '-')

      weapon = Weapon.find_or_initialize_by(name: name)
      weapon.update!(
        weapon_type: weapon_type,
        rarity: rarity,
        region: WEAPON_REGIONS.fetch(name, "base"),
        image_url: "/images/weapons/#{filename}.png"
      )

      # e.g. "Xiangli Yao" => xiangli_yao
      # e.g. "Rover-Aero" => rover_aero
      # e.g. "Lux & Umbra" => :lux_umbra
      # e.g. "Gauntlets#21D" => :gauntlets21d
      # e.g. "Loong's Pearl" => :loongs_pearl
      lookup_key = filename.gsub('-', '_')
      $SEED_DATA[lookup_key.to_sym] = weapon
    end
  end
end

puts "  --> Weapons created succesfully."
