# "Log a run": choose a farmed place and a number of runs, see the average drops,
# correct them, and add them to the inventory. RunLog does the work.
class InventoryRunsController < ApplicationController
  STALE_NOTICE = "Your inventory or SOL3 phase changed since this preview, so nothing was added. " \
                 "If you had already confirmed once, that one is saved.".freeze

  def new
    @log = build_log
    @log.valid? if @log.problem == :bad_runs # for the message
    render_dialog({ unknown_place: :not_found, bad_runs: :unprocessable_content }.fetch(@log.problem, :ok))
  end

  def create
    @log = build_log

    if @log.problem
      @log.valid?
      return render_dialog(@log.problem == :unknown_place ? :not_found : :unprocessable_content)
    end

    case @log.apply!(params[:token])
    when :added then finish
    when :invalid
      # Keep the token that was sent: a fresh one would let a repeat of an old form add again.
      @token = params[:token].is_a?(String) ? params[:token] : ""
      render_dialog(:unprocessable_content)
    else
      @log = build_log # a fresh token; the typed numbers stay
      @notice = STALE_NOTICE
      render_dialog(:unprocessable_content)
    end
  end

  private

  def build_log
    RunLog.new(user: current_player, place: params[:place], runs: params[:runs], got: typed_drops)
  end

  # Only known material ids are read; anything else in the hash is dropped.
  def typed_drops
    raw = params[:got]
    raw.is_a?(ActionController::Parameters) ? raw.permit(*Material.ids.map(&:to_s)).to_h : {}
  end

  def render_dialog(status)
    options = { formats: [ :html ], status: status }
    options[:layout] = false if turbo_frame_request?
    render :new, **options
  end

  def finish
    message = "Added the drops from #{@log.runs} #{"run".pluralize(@log.runs)} of #{@log.name} to your inventory."

    respond_to do |format|
      format.turbo_stream do
        flash.now[:notice] = message
        render :create
      end
      format.html { redirect_to optimizer_path(run: 1), notice: message }
    end
  end
end
