class ApiKey < ApplicationRecord
  belongs_to :user

  attr_reader :raw_token

  validates :name, presence: true, length: { maximum: 50 }
  validate :api_key_limit, on: :create

  before_create :generate_token

  def generate_token
    @raw_token = "pt_#{SecureRandom.urlsafe_base64(32)}"
    self.token = Digest::SHA256.hexdigest(@raw_token)
  end

  private

  # The lock makes keys created at the same moment wait and count each other.
  def api_key_limit
    user.lock!("FOR NO KEY UPDATE")
    if user.api_keys.count >= 3
      errors.add(:base, "Maximum of 3 API Keys allowed")
    end
  end
end
