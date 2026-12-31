class InventoryQuickEntriesController < ApplicationController
  before_action :load_list

  def show
  end

  def update
    quantities = submitted(:quantities)
    shown = submitted(:shown)
    result = InventoryBulkUpdater.call(user: current_player, quantities: quantities, shown: shown)
    @errors = result[:errors]

    if @errors.any?
      keep_edits(quantities, shown, result)
      render :show, status: :unprocessable_content
    else
      redirect_to inventory_quick_entry_path(all: (1 if @show_all)), notice: saved_message(result[:updated])
    end
  end

  private

  def load_list
    @show_all = params[:all].present?
    @list = InventoryQuickEntryList.call(user: current_player, show_all: @show_all)
  end

  # Only edited fields keep what was typed; the rest show what is owned now, so they
  # do not look edited on the next save. After a conflict a field starts from the
  # current number, so saving again goes through.
  def keep_edits(quantities, shown, result)
    edited = result[:edited].map(&:to_s)
    @values = quantities.slice(*edited)
    @shown = shown.slice(*edited).merge(result[:conflicts].transform_keys(&:to_s))

    # A plan may have been removed meanwhile; what was typed must not disappear.
    listed = @list[:groups].flat_map { |group| group[:items].map { |item| item[:material].id } }
    return if (result[:edited] - listed).empty?

    @show_all = true
    @list = InventoryQuickEntryList.call(user: current_player, show_all: true)
  end

  # Only known material ids are read; anything else in the hash is dropped.
  def submitted(name)
    raw = params[name]
    raw.is_a?(ActionController::Parameters) ? raw.permit(*Material.ids.map(&:to_s)).to_h : {}
  end

  def saved_message(count)
    count.zero? ? "Nothing changed." : "Saved #{count} #{"material".pluralize(count)}."
  end
end
