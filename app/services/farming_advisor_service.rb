class FarmingAdvisorService < ApplicationService
  CACHE_TTL = 1.day

  # Builds the advisor for a user's plans (same inputs the optimizer page shows).
  def self.for(user:, plans: nil, plan: nil)
    chosen = Array(plans || plan)
    optimizer = OptimizerService.call(user: user, plans: chosen)
    new(
      results: optimizer[:results],
      farming_priority: FarmingPriorityService.call(optimizer[:results]),
      chain_coverage: optimizer[:chain_coverage],
      plan_names: chosen.map { |chosen_plan| chosen_plan.subject.name }
    )
  end

  def initialize(results:, farming_priority:, chain_coverage:, plan_names: [])
    @plan_names = plan_names
    @results = results
    @farming_priority = farming_priority
    @chain_coverage = chain_coverage
  end

  # Synchronous: cached advice if present, otherwise one LLM call (used by the job).
  def call
    return nil unless advisable?

    cached_advice || generate
  end

  def advisable?
    @results.present?
  end

  def cached_advice
    Rails.cache.read(cache_key) if advisable?
  end

  # Calls the LLM and caches a real answer; the fallback message is never cached.
  def generate
    LlmClient.ask(prompt).tap do |response|
      Rails.cache.write(cache_key, response, expires_in: CACHE_TTL) unless LlmClient.fallback?(response)
    end
  end

  def cache_key
    "farming_advice/#{Digest::SHA256.hexdigest(prompt)}"
  end

  # Short-lived markers that let the web request and the job coordinate.
  def pending_key = "#{cache_key}/pending"

  def failed_key = "#{cache_key}/failed"

  private

  def prompt
    <<~PROMPT
      You are a helpful, calm field guide briefing a Rover in Wuthering Waves.
      Always address the Rover directly. Keep your tone practical like a knowledgeable companion giving clear advice.

      Material deficits, farming estimates, and synthesis opportunities:
      #{format_deficits}#{plan_order_note}

      Note: materials with type enemy_drop have no Waveplate farming source. They must be hunted from open-world enemies. They CAN be partially or fully covered through synthesis if lower tier surplus exists.
      Materials with type flower have no Waveplate farming source and cannot be synthesized. They must be gathered from fixed open-world locations.

      Farming priority ranked by efficiency:
      #{format_priority}

      Runs needed, one line per place to farm:
      #{format_runs}

      Note: Prioritize Weekly Challenge (weekly_boss_drop) materials when available. Their rewards can be claimed only 3 times per week, one limit shared by every weekly boss, and it resets weekly. Boss Challenge (boss_drop) materials have no weekly limit.

      Give a specific recommendation as one short paragraph of at most 5 sentences. Name the source to hit first and why.
      Mention every place in the runs needed list with its number of runs exactly once. Group places of the same type in one sentence. If space is short, go over 5 sentences rather than leave a place out.
      Plain text only: no lists, no headings, and no summary at the end that repeats what you already said.
      If more than 3 weekly boss runs are needed, say to claim 3 each week and farm the other places in between, not to finish all weekly runs first.
      Put all open-world materials (enemy_drop and flower) in one sentence, and everything synthesis covers in another.
      Always phrase advice in forward-looking terms. For example, say "you can cover X through synthesis, so no farming needed" rather than "you have already covered X".
      If synthesis fully covers a deficit, tell the Rover they do not need to farm that material.
      If synthesis partially covers a deficit, tell the Rover how much farming is still needed.
      If an enemy_drop deficit is not covered by synthesis, tell the Rover they need to hunt for it in the open world.
      If a flower deficit exists, tell the Rover they need to gather it from the open world.
      Use only the numbers provided above. Do not use em dashes.
    PROMPT
  end

  # With several plans the player has ranked them; tell the model so ties go to the top plans.
  def plan_order_note
    return "" if @plan_names.size < 2

    ranked = @plan_names.each_with_index.map { |name, index| "#{index + 1}. #{name}" }.join(", ")
    "\n\nThe Rover's plans in priority order (earlier plans come first): #{ranked}.\n" \
      "When two farming options are close, favor the materials the earlier plans need."
  end

  def format_deficits
    @results.map do |material_id, data|
      material = data[:material]
      deficit = data[:deficit]
      first_source = data[:sources].values.first
      chain = @chain_coverage[material_id]

      line = "- #{material.name} (rarity #{material.rarity}, type: #{material.material_type}): deficit #{deficit}"

      if material.material_type == "flower"
        line += " [no Waveplate source, open-world gather only]"
      elsif material.material_type == "enemy_drop"
        if chain
          line += " [no Waveplate source, open-world hunt only, synthesis can cover #{chain} units]"
        else
          line += " [no Waveplate source, open-world hunt only, no synthesis coverage available]"
        end
      elsif material.sources.empty?
        line += " [no Waveplate source, not dropped by any challenge or boss, comes from quests and other rewards]"
      else
        line += if first_source
          farming_estimate(data, first_source)
        else
          " [does not drop at the Rover's SOL3 phase yet]"
        end

        # The optimizer's run counts already include crafting; this adds only what they do not say.
        if chain && !(first_source && data.key?(:extras))
          if chain >= deficit
            line += ", synthesis fully covers this deficit -- no farming needed"
          else
            line += ", synthesis from lower tiers can cover #{chain} units, #{deficit - chain} still needed"
          end
        end
      end

      line
    end.join("\n")
  end

  def farming_estimate(data, source)
    forgery = data[:material].material_type == FarmingRoute::FORGERY_TYPE

    if source[:estimated_runs].zero?
      covered_by = forgery ? "synthesis from lower tiers the Rover owns" : "what the other runs listed here also give"
      return ", fully covered by #{covered_by} -- no farming needed"
    end

    estimate = ", estimated #{source[:estimated_runs]} #{"run".pluralize(source[:estimated_runs])} at #{data[:sources].keys.first}"
    estimate += " (one shared count for every rarity of this set, synthesis included)" if forgery
    estimate += " after subtracting about #{data[:from_other_runs]} that the other runs give" if data[:from_other_runs].to_i.positive?
    estimate
  end

  # One line per place. A forgery set shares one run count; Shell Credit and EXP are
  # separate runs at the same place, so they are listed side by side.
  def format_runs
    runs = @results.values.filter_map do |data|
      name, source = data[:sources].first
      next if source.nil? || source[:estimated_runs].zero?

      purpose = data[:material].material_type == FarmingRoute::FORGERY_TYPE ? "the forgery set" : data[:material].name
      [ name, "#{source[:estimated_runs]} #{"run".pluralize(source[:estimated_runs])} for #{purpose}" ]
    end
    return "- none" if runs.empty?

    runs.uniq.group_by(&:first).map { |name, entries| "- #{name}: #{entries.map(&:last).join(", ")}" }.join("\n")
  end

  def format_priority
    @farming_priority.each_with_index.map do |entry, index|
      "#{index + 1}. #{entry[:source_label]} - covers #{entry[:material_count]} #{"material".pluralize(entry[:material_count])}, #{entry[:waveplate_cost]} Waveplates/run"
    end.join("\n")
  end
end
