require "test_helper"

class FinishSoonerHelperTest < ActionView::TestCase
  setup { @plan = Plan.new(subject: Resonator.find_by!(name: "Aalto")) }

  def timeline(total, minutes: total * 6) = { total: total, minutes: minutes, ready: minutes.zero? }

  def option(kind, from: nil, to: nil, skills: [], before: timeline(5320), after: timeline(4660), runs_saved: 15)
    FinishSooner::Option.new(kind: kind, plan: @plan, from: from, to: to, skills: skills,
                             before: before, after: after, runs_saved: runs_saved)
  end

  def text(option) = [ finish_sooner_title(option), finish_sooner_time(option), finish_sooner_note(option) ]

  test "one skill" do
    assert_equal [
      "Aalto: stop Forte Circuit at level 8 instead of 10",
      "2 days 18 h sooner",
      "You give up 2 levels of that skill for now. 15 fewer runs, 660 fewer Waveplates. Everything is done in 19 days 10 h."
    ], text(option(:skill, from: 10, to: 8, skills: [ "forte_circuit" ]))
  end

  test "several skills are named, and one level is singular" do
    skills = option(:skill, from: 10, to: 9, skills: PlanForm::SKILLS)

    assert_equal "Aalto: stop one skill at level 9 instead of 10", finish_sooner_title(skills)
    assert_match "You give up 1 level of that skill for now. The same for Basic Attack, Resonance Skill, " \
                 "Forte Circuit, Resonance Liberation or Intro Skill. 15 fewer runs", finish_sooner_note(skills)
    assert_match "The same for Basic Attack or Intro Skill.",
                 finish_sooner_note(option(:skill, from: 10, to: 8, skills: %w[basic_attack intro_skill]))
  end

  test "level" do
    level = option(:level, from: 90, to: 80)

    assert_equal "Aalto: stay at level 80 instead of 90", finish_sooner_title(level)
    assert_match "You give up the last 10 levels for now. The ascension rank stays as planned. 15 fewer", finish_sooner_note(level)
    assert_match "You give up the last level for now.", finish_sooner_note(option(:level, from: 90, to: 89))
  end

  test "rank, with and without a level drop" do
    drops = option(:rank, from: 90, to: 80)
    stays = option(:rank, from: 80, to: 80)

    assert_equal "Aalto: leave out ascension rank 6", finish_sooner_title(drops)
    assert_equal "Aalto: leave out ascension rank 6", finish_sooner_title(stays)
    assert_match "You give up that rank and stop at level 80 instead of 90 for now. 15 fewer", finish_sooner_note(drops)
    assert_match "You give up that rank for now. The level stays as planned. 15 fewer", finish_sooner_note(stays)
  end

  test "moving a plan first" do
    first = option(:plan_first, before: timeline(3360), after: timeline(2480), runs_saved: 0)

    assert_equal [
      "Finish Aalto first",
      "Aalto done 3 days 16 h sooner",
      "Your other plans wait longer, and everything together takes as long as before. It is done in 10 days 8 h instead of 14 days."
    ], text(first)
    assert_match "It is ready now instead of in 14 days.",
                 finish_sooner_note(option(:plan_first, before: timeline(3360), after: timeline(0)))
  end

  test "more runs or Waveplates, singular forms and thousands" do
    more = option(:level, from: 90, to: 80, after: timeline(5360, minutes: 1000), runs_saved: -1)
    one = option(:level, from: 90, to: 80, after: timeline(5319), runs_saved: 1)
    many = option(:level, from: 90, to: 80, before: timeline(5320), after: timeline(1000), runs_saved: 1200)

    assert_match "1 more run, 40 more Waveplates.", finish_sooner_note(more)
    assert_match "1 fewer run, 1 fewer Waveplate.", finish_sooner_note(one)
    assert_match "1,200 fewer runs, 4,320 fewer Waveplates.", finish_sooner_note(many)
  end

  test "ready after the change" do
    assert_match "Everything is ready now.", finish_sooner_note(option(:rank, from: 90, to: 80, after: timeline(0)))
  end
end
