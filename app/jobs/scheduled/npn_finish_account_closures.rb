# frozen_string_literal: true

module Jobs
  # Goes on with closed accounts whose files are still there, because the forum was
  # restarted at the wrong moment or a file couldn't be deleted. Works while the
  # plugin is switched off too: the account is gone, and its files have to follow.
  class NpnFinishAccountClosures < ::Jobs::Scheduled
    every 30.minutes

    def execute(_args)
      DiscourseNpnCritiqueEngagement::AccountClosure
        .where(state: "files")
        .or(DiscourseNpnCritiqueEngagement::AccountClosure.where("follow_up <> '{}'"))
        .where(updated_at: ..15.minutes.ago)
        .pluck(:id)
        .each { |id| ::Jobs.enqueue(:npn_finish_account_closure, closure_id: id) }
    end
  end
end
