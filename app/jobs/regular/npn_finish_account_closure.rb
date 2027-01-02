# frozen_string_literal: true

module Jobs
  # What comes after an account was closed for good: its photographs' files, and
  # what the forum still shows of them in its search and its link previews. It can
  # run again as often as needed, and goes on with what's left.
  class NpnFinishAccountClosure < ::Jobs::Base
    def execute(args)
      closure = DiscourseNpnCritiqueEngagement::AccountClosure.find_by(id: args[:closure_id])
      return if closure.nil? || !closure.done?

      DiscourseNpnCritiqueEngagement::AccountClosing::FollowUp.new(closure).run
    end
  end
end
