# Saves the quick entry form: a hash of material id => what was typed. It is
# all or nothing: if any entry cannot be read as a quantity nothing is saved and
# each bad entry is returned with a message, so the person can fix it and resubmit.
# A blank entry means zero. Unknown material ids are ignored.
#
# `shown` is what each field held when the page was opened. A field still equal to
# it was not edited and is not saved, so it cannot undo a newer number. If an edited
# field's number also changed elsewhere, nothing is saved and it is reported in
# `conflicts` (with a message in `errors`), so the person can check and save again.
# Without a readable shown value a field counts as edited and is not checked.
#
# Returns { updated:, errors: { id => message }, edited: [ ids ], conflicts: { id => quantity now } }.
class InventoryBulkUpdater < ApplicationService
  def initialize(user:, quantities:, shown: {})
    @user = user
    @quantities = quantities.to_h.transform_keys(&:to_i)
    @shown = shown.to_h.transform_keys(&:to_i).transform_values { |raw| QuantityParser.parse(raw.to_s) }
  end

  def call
    materials = Material.where(id: @quantities.keys).index_by(&:id)
    parsed = {}
    errors = {}

    @quantities.each do |material_id, raw|
      material = materials[material_id] or next
      value = raw.to_s.strip.empty? ? 0 : QuantityParser.parse(raw.to_s, suffixes: true)

      if value.nil?
        errors[material_id] = "Enter a whole number, such as 1200, 1,200 or 25k."
      elsif value > QuantityParser::MAX
        errors[material_id] = "That is more than #{ActiveSupport::NumberHelper.number_to_delimited(QuantityParser::MAX)}."
      elsif value != @shown[material_id]
        parsed[material.id] = value
      end
    end

    return { updated: 0, errors: errors, edited: parsed.keys + errors.keys, conflicts: {} } if errors.any?

    save(parsed)
  end

  private

  def save(edited)
    changed = conflicts = nil

    InventoryItem.transaction do
      owned = @user.lock_inventory(edited.keys)
      changed = edited.reject { |id, quantity| owned[id] == quantity }
      conflicts = owned.slice(*changed.keys).select { |id, quantity| @shown[id] && @shown[id] != quantity }
      raise ActiveRecord::Rollback if conflicts.any? || changed.empty?

      @user.save_inventory(changed)
    end

    { updated: conflicts.any? ? 0 : changed.size, edited: edited.keys, conflicts: conflicts,
      errors: conflicts.to_h { |id, quantity| [ id, conflict_message(id, quantity) ] } }
  end

  def conflict_message(material_id, now)
    "You have #{delimited(now)} now, not #{delimited(@shown[material_id])} as when you opened this page. " \
      "Check your number, then save again."
  end

  def delimited(number) = ActiveSupport::NumberHelper.number_to_delimited(number)
end
