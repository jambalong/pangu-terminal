# Someone using the app without an account. Not a table: their plans and inventory
# rows carry the random token from their cookie, and their SOL3 phase is a cookie.
# Answers the same questions as a User, so the services take either.
class Guest
  include InventoryOwner

  TOKEN_FORMAT = /\A[A-Za-z0-9_-]{8,64}\z/

  attr_reader :token, :sol3_phase

  def self.valid_token?(token)
    token.is_a?(String) && token.valid_encoding? && token.match?(TOKEN_FORMAT)
  end

  # A blank token would match every account's rows (their guest_token is NULL).
  def initialize(token:, sol3_phase: nil)
    raise ArgumentError, "a guest needs a token" unless self.class.valid_token?(token)

    @token = token
    phase = Integer(sol3_phase.to_s, 10, exception: false)
    @sol3_phase = phase if DropRate::SOL3_PHASES.include?(phase)
  end

  def inventory_key = { guest_token: token }

  def inventory_items = InventoryItem.where(user_id: nil, guest_token: token)

  def plans = Plan.where(user_id: nil, guest_token: token)

  # Marks the data as still in use, so the cleanup keeps it.
  def touch
    plans.update_all(updated_at: Time.current)

    InventoryItem.transaction do
      lock_whole_inventory # update_all alone locks in no fixed order
      inventory_items.update_all(updated_at: Time.current)
    end
  end
end
