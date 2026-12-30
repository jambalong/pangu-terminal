module PagesHelper
  # Game version the seeded data covers.
  def game_version
    GameData::EncoreClient.config["game_version"]
  end
end
