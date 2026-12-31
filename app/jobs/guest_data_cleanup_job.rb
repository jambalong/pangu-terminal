# Daily cleanup of abandoned guest data. The free host has no scheduler, so the
# first page view of the day starts it (ApplicationController#start_guest_cleanup).
class GuestDataCleanupJob < ApplicationJob
  # Visits count since release 2.4.0. Before this day, a guest who visits often but
  # has not edited anything for a while would still look abandoned.
  STARTS_ON = Date.new(2027, 4, 15)

  # Each process asks the shared cache at most once a day, so this costs nothing per request.
  class << self
    attr_accessor :checked_on

    def enqueue_daily
      return if checked_on == Date.current || Date.current < STARTS_ON

      self.checked_on = Date.current
      claimed = Rails.cache.write("guest_data_cleanup/#{Date.current}", true, unless_exist: true, expires_in: 2.days)
      perform_later if claimed
    rescue => e
      Rails.logger.error("Guest cleanup could not start: #{e.class} #{e.message.to_s.truncate(200)}")
    end
  end

  def perform
    result = GuestDataPruner.call(apply: true)
    Rails.logger.info("Guest cleanup: deleted #{result[:plans]} plan(s) and #{result[:items]} inventory row(s) unused for #{GuestDataPruner::DEFAULT_AGE.inspect}")
  end
end
