module OptimizersHelper
  # "Ready now", "45 min", "7 h 30 min", "9 days 6 h": a duration in plain words.
  def waveplate_duration(minutes)
    return "Ready now" if minutes <= 0

    days, rest = minutes.divmod(24 * 60)
    hours, mins = rest.divmod(60)

    parts = []
    parts << "#{days} #{"day".pluralize(days)}" if days.positive?
    parts << "#{hours} h" if hours.positive?
    parts << "#{mins} min" if mins.positive? && days.zero?
    parts.join(" ")
  end

  # Heading for the optimizer's plan card: one plan by name, otherwise a count.
  def selection_title(plans, all_selected)
    return plans.first.subject.name if plans.one? && !all_selected

    all_selected ? "All plans (#{plans.size})" : "#{plans.size} plans"
  end

  def selection_subtitle(plans, all_selected)
    return "#{plans.first.subject_type.upcase} PLAN LOADED" if plans.one? && !all_selected

    truncate(plans.map { |plan| plan.subject.name }.to_sentence(last_word_connector: ", "), length: 70)
  end

  def material_card_attrs(data)
    attrs = { class: "optimizer-material-card" }
    if data[:sources].empty?
      attrs[:class] += " hidden"
      attrs[:data] = { toggle_target: "item" }
    end
    attrs
  end

  # What the runs on a material card include, in plain words.
  def material_run_notes(data)
    source = data[:sources].values.first
    return [] unless source

    notes = []
    if source[:source_type] == "forgery_challenge"
      notes << (source[:estimated_runs].zero? ? "Craft it from lower tiers you own" : "Shared by the whole set, crafting included")
    end
    notes << "Your other runs give about #{number_with_delimiter(data[:from_other_runs])}" if data[:from_other_runs].to_i.positive?
    if data[:extras].present?
      given = data[:extras].map { |material, quantity| "#{number_with_delimiter(quantity)} #{material.name}" }
      notes << "Also gives about #{given.to_sentence}"
    end
    notes
  end

  # [ label, place key ] for every place in the results, those with runs left first.
  def log_run_places(results)
    places = results.values.flat_map do |data|
      data[:sources].map do |name, source|
        type = data[:material].material_type
        { key: RunLog.place_key(source_id: source[:id], source_type: source[:source_type], material_type: type),
          name: RunLog.place_name(name, source[:source_type], type),
          runs: source[:estimated_runs] }
      end
    end
    places = places.group_by { |place| place[:key] }.values.map { |same| same.max_by { |place| place[:runs] } }

    places.partition { |place| place[:runs].positive? }.flatten(1).map do |place|
      left = " (about #{number_with_delimiter(place[:runs])} #{"run".pluralize(place[:runs])} left)" if place[:runs].positive?
      [ "#{place[:name]}#{left}", place[:key] ]
    end
  end

  # Why a needed material has no farming source on its card.
  def no_source_label(material)
    return "Open-world only" if material.material_type.in?(%w[flower enemy_drop])

    material.sources.any? ? "Not at your SOL3 phase yet" : "No Waveplate source"
  end
end
