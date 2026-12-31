# The words for one FinishSooner::Option.
module FinishSoonerHelper
  include OptimizersHelper # waveplate_duration

  def finish_sooner_title(option)
    name = option.plan.subject.name

    case option.kind
    when :skill
      skill = option.skills.one? ? option.skills.first.titleize : "one skill"
      "#{name}: stop #{skill} at level #{option.to} instead of #{option.from}"
    when :level then "#{name}: stay at level #{option.to} instead of #{option.from}"
    when :rank then "#{name}: leave out ascension rank #{option.rank}"
    when :plan_first then "Finish #{name} first"
    end
  end

  def finish_sooner_time(option)
    sooner = "#{waveplate_duration(option.minutes_saved)} sooner"
    option.kind == :plan_first ? "#{option.plan.subject.name} done #{sooner}" : sooner
  end

  # What is given up, then what the change gets.
  def finish_sooner_note(option)
    "#{finish_sooner_cost(option)} #{finish_sooner_gain(option)}"
  end

  private

  def finish_sooner_cost(option)
    case option.kind
    when :skill then finish_sooner_skill_cost(option)
    when :level
      levels = option.from - option.to
      "You give up the last #{levels == 1 ? "level" : "#{levels} levels"} for now. The ascension rank stays as planned."
    when :rank
      return "You give up that rank for now. The level stays as planned." if option.from == option.to

      "You give up that rank and stop at level #{option.to} instead of #{option.from} for now."
    when :plan_first then "Your other plans wait longer, and everything together takes as long as before."
    end
  end

  def finish_sooner_skill_cost(option)
    cost = "You give up #{pluralize(option.from - option.to, "level")} of that skill for now."
    return cost if option.skills.one?

    names = option.skills.map(&:titleize).to_sentence(two_words_connector: " or ", last_word_connector: " or ")
    "#{cost} The same for #{names}."
  end

  def finish_sooner_gain(option)
    time = waveplate_duration(option.after[:minutes])

    if option.kind == :plan_first
      before = waveplate_duration(option.before[:minutes])
      return "It is ready now instead of in #{before}." if option.after[:ready]

      "It is done in #{time} instead of #{before}."
    else
      saved = "#{fewer_or_more(option.runs_saved, "run")}, #{fewer_or_more(option.waveplates_saved, "Waveplate")}."
      "#{saved} #{option.after[:ready] ? "Everything is ready now." : "Everything is done in #{time}."}"
    end
  end

  # A negative saving is a cost.
  def fewer_or_more(saved, noun)
    "#{number_with_delimiter(saved.abs)} #{saved.negative? ? "more" : "fewer"} #{noun.pluralize(saved.abs)}"
  end
end
