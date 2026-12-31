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
    @user.with_lock do
      claim_plans
      @user.update!(sol3_phase: @guest.sol3_phase) if @user.sol3_phase.nil? && @guest.sol3_phase
      { inventory: claim_inventory }
    end
  end

  private

  def claim_plans
    planned = @user.plans.pluck(:subject_type, :subject_id).to_set

    @guest.plans.each do |plan|
      if planned.include?([ plan.subject_type, plan.subject_id ])
        plan.destroy!
      else
        plan.update!(user_id: @user.id, guest_token: nil)
      end
    end
  end

  def claim_inventory
    quantities = @guest.inventory_items.where("quantity > 0").pluck(:material_id, :quantity).to_h
    result = if quantities.empty? then :none
    elsif @user.owns_anything? then :kept_account
    else
      @user.save_inventory(quantities)
      :moved
    end

    @guest.inventory_items.delete_all
    result
  end
end
