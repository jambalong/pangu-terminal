# Deletes the plans and inventory of guests who have not been back for a while.
# A guest is kept whole: if any plan or inventory row changed since the cutoff,
# everything they have stays (a visit counts, see CurrentPlayer#note_visit).
# Never touches rows that belong to an account. Dry run unless apply: true.
#
# GuestDataCleanupJob runs it once a day; `bin/rails plans:prune_guests` previews it.
class GuestDataPruner < ApplicationService
  DEFAULT_AGE = 90.days

  def initialize(older_than: DEFAULT_AGE, apply: false)
    @cutoff = older_than.ago
    @apply = apply
  end

  # Returns { plans: n, items: n, deleted: true or false }.
  def call
    guests = [ Plan, InventoryItem ].map { |model| model.where(user_id: nil).where.not(guest_token: nil) }
    active = guests.map { |rows| rows.where(updated_at: @cutoff..).select(:guest_token) }
    plans, items = guests.map { |rows| active.reduce(rows) { |scope, tokens| scope.where.not(guest_token: tokens) } }

    ApplicationRecord.transaction(isolation: (:repeatable_read if ApplicationRecord.connection.open_transactions.zero?)) do
      counts = @apply ? delete(plans, items) : [ plans.count, items.count ]
      { plans: counts[0], items: counts[1], deleted: @apply }
    end
  end

  private

  # Locks the inventory rows in the order saves use (material, within one guest), so
  # the two wait for each other instead of deadlocking. Returns [ plans, items ] deleted.
  def delete(plans, items)
    items.order(:guest_token, :material_id).lock.pluck(:id)
    [ items, plans ].map(&:delete_all).reverse
  end
end
