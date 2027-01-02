# frozen_string_literal: true

module DiscourseNpnCritiqueEngagement
  # One member's account being closed by an administrator. There is only ever
  # one row per member, so a second press can't start a second run. Afterwards
  # the row says that the account was closed, when and by whom, and how many
  # things went. It holds neither the member's name nor anything they wrote, except
  # for the addresses of their threads until `follow_up` is done.
  class AccountClosure < ActiveRecord::Base
    self.table_name = "npn_account_closures"

    # waiting: the job is queued. running: it works, and can still undo it all.
    # stopped: nothing was changed, and `reason` says why. files: the account is
    # gone, and its photographs' files are next. closed: done.
    STATES = %w[waiting running stopped files closed].freeze
    BUSY_STATES = %w[waiting running].freeze
    DONE_STATES = %w[files closed].freeze

    belongs_to :acting_user, class_name: "User"

    validates :state, inclusion: { in: STATES }

    # Starts over after a run that stopped. Raises Stop when there is nothing to
    # start, because it's being done or was done already.
    def self.start!(user:, acting_user:, digest:, chosen:)
      transaction do
        closure = create_or_find_by!(user_id: user.id) { |c| c.acting_user_id = acting_user.id }
        fresh = closure.previously_new_record?
        closure.lock!
        raise AccountClosing::Stop.new(:already_closed) if closure.done?
        raise AccountClosing::Stop.new(:already_running) if !fresh && closure.busy?

        closure.update!(
          acting_user_id: acting_user.id,
          state: "waiting",
          attempt: fresh ? 1 : closure.attempt + 1,
          digest: digest,
          chosen: chosen,
          reason: nil,
          result: {
          },
        )
        closure
      end
    end

    # Only one job gets to run an attempt. One that Sidekiq starts a second time,
    # after a restart for example, finds that it was taken and does nothing. So does
    # one that waited so long that the page says it never started.
    def claim!(number)
      self
        .class
        .where(id: id, state: "waiting", attempt: number)
        .where("updated_at > ?", AccountClosing::Progress::SILENCE.ago)
        .update_all(state: "running", updated_at: Time.zone.now) == 1 && reload.present?
    end

    def done?
      DONE_STATES.include?(state)
    end

    # A run that was killed can't say so itself. The database undid its work, and
    # only the word "running" is left.
    def busy?
      return false if BUSY_STATES.exclude?(state)
      return true if AccountClosing::Progress.new(id).alive?
      updated_at > AccountClosing::Progress::SILENCE.ago
    end

    def shown_state
      return state if BUSY_STATES.exclude?(state)
      busy? ? state : "stopped"
    end

    def shown_reason
      return reason if BUSY_STATES.exclude?(state)
      return if busy?
      state == "waiting" ? "never_started" : "interrupted"
    end
  end
end

# == Schema Information
#
# Table name: npn_account_closures
#
#  id             :bigint           not null, primary key
#  attempt        :integer          default(1), not null
#  chosen         :jsonb            not null
#  closed_at      :datetime
#  digest         :string
#  file_ids       :jsonb            not null
#  follow_up      :jsonb            not null
#  reason         :string
#  result         :jsonb            not null
#  state          :string           default("waiting"), not null
#  created_at     :datetime         not null
#  updated_at     :datetime         not null
#  acting_user_id :integer          not null
#  user_id        :integer          not null
#
# Indexes
#
#  index_npn_account_closures_on_user_id  (user_id) UNIQUE
#
