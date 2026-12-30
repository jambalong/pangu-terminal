# How long a number of Waveplates takes: regeneration, or the weekly claim limit if that is slower.
#
# Game values (confirmed by the owner on 2026-10-24): one Waveplate regenerates
# every 6 minutes, and the Waveplate bar holds at most 240, which is also one
# day of regeneration. The optimizer's total is the Waveplates the plan still
# needs; `banked` is what the player already has, so only the rest has to
# regenerate. Weekly boss rewards can be claimed 3 times a week, one pool for
# every weekly boss, so the last claims open up after (weeks of claims - 1)
# resets, at most that many full weeks from now. This assumes none of this week's
# claims are used yet. Returns minutes and whole days/hours for the views to format.
class WaveplateTimeline < ApplicationService
  REGEN_MINUTES = 6
  CAP = 240
  PER_DAY = 24 * 60 / REGEN_MINUTES
  WEEKLY_CLAIMS = 3
  WEEK_MINUTES = 7 * 24 * 60

  def initialize(total:, banked: 0, weekly_runs: 0)
    @total = total.to_i
    @banked = banked.to_i.clamp(0, CAP)
    @weekly_runs = weekly_runs.to_i
  end

  def call
    needed = [ @total - @banked, 0 ].max
    regeneration = needed * REGEN_MINUTES
    claim_weeks = @weekly_runs.ceildiv(WEEKLY_CLAIMS)
    claim_wait = [ claim_weeks - 1, 0 ].max * WEEK_MINUTES
    minutes = [ regeneration, claim_wait ].max

    {
      total: @total,
      banked: @banked,
      needed: needed,
      minutes: minutes,
      days: minutes / (24 * 60),
      hours: minutes % (24 * 60) / 60,
      ready: minutes.zero?,
      weekly_runs: @weekly_runs,
      claim_weeks: claim_weeks,
      weekly_limited: claim_wait > regeneration,
      per_day: PER_DAY,
      cap: CAP
    }
  end
end
