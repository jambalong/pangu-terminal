# Moves what a guest entered into the account they sign in to.
#
# Plans move unless the account already plans the same subject. The inventory moves
# only into an account that has none: mixing two inventories would give wrong totals,
# so an account's own numbers always win. The SOL3 phase fills an unset one.
#
# Returns { inventory: :moved, :kept_account or :none }.
class GuestDataClaim < ApplicationService
  def initialize(user:, guest:)
    @user = user
    @guest = guest
  end

  def call
    # A plain row lock also blocks the foreign key check of a save that adds a row for
    # this account while that save holds rows the claim needs, so they would deadlock.
    # Two claims still exclude each other.
    @user.with_lock("FOR NO KEY UPDATE") do
      claim_plans
      @user.update!(sol3_phase: @guest.sol3_phase) if @user.sol3_phase.nil? && @guest.sol3_phase
      { inventory: claim_inventory }
    end
  end

  private

  def claim_plans
    planned = @user.plans.pluck(:subject_type, :subject_id).to_set

    @guest.plans.each do |plan|
      if planned.add?([ plan.subject_type, plan.subject_id ])
        plan.update!(user_id: @user.id, guest_token: nil)
      else
        plan.destroy!
      end
    end
  end

  # Every material is locked, the guest's and then the account's, before anything is
  # decided: a lock on the rows that exist would miss one that a save is adding.
  def claim_inventory
    ids = Material.ids
    quantities = @guest.lock_inventory(ids).select { |_material_id, quantity| quantity.positive? }
    account = @user.lock_inventory(ids)

    result = if quantities.empty? then :none
    elsif account.values.any?(&:positive?) then :kept_account
    else
      @user.save_inventory(quantities)
      :moved
    end

    @guest.inventory_items.delete_all
    result
  end
end
