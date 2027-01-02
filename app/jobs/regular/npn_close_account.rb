# frozen_string_literal: true

module Jobs
  # Runs one attempt at closing an account. Never starts by itself a second time:
  # after a stop an administrator looks again and presses the button again.
  class NpnCloseAccount < ::Jobs::Base
    sidekiq_options retry: false

    def execute(args)
      closure = DiscourseNpnCritiqueEngagement::AccountClosure.find_by(id: args[:closure_id])
      return if closure.nil? || !closure.claim!(args[:attempt])

      DiscourseNpnCritiqueEngagement::AccountClosing::Closer.new(closure).run
    end
  end
end
