# frozen_string_literal: true

module DiscourseNpnCritiqueEngagement
  module AccountClosing
    # How far a run is. It lives in Redis, because nothing that the run writes to
    # the database can be seen before the end. It also shows that the run is alive.
    class Progress
      SILENCE = 10.minutes
      EVERY = 1 # second

      def initialize(closure_id)
        @key = "npn-account-closure-#{closure_id}"
        @done = 0
      end

      def start(total)
        @total = total
        write
      end

      def step(amount = 1)
        @done += amount
        write if Process.clock_gettime(Process::CLOCK_MONOTONIC) - @written >= EVERY
      end

      def keep_alive
        write
      end

      def finish
        ::Discourse.redis.del(@key)
      end

      def alive?
        ::Discourse.redis.exists?(@key)
      end

      def read
        value = ::Discourse.redis.get(@key)
        value ? JSON.parse(value) : nil
      end

      private

      def write
        @written = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        ::Discourse.redis.setex(@key, SILENCE.to_i, { done: @done, total: @total }.to_json)
      end
    end
  end
end
