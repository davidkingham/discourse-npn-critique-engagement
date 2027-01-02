# frozen_string_literal: true

module DiscourseNpnCritiqueEngagement
  module AccountClosing
    # After a run has become final. Nothing here can be undone, or has to be: it
    # brings up to date what's made of posts and threads, and deletes the files.
    # The run leaves a list of what to do, so that this can start over.
    class FollowUp
      # What the run leaves. The list goes as soon as it's done.
      def self.list(inventory:, traces:, edited:, rebuild_ids:)
        {
          # Other members' posts are found by the title of their thread too.
          topic_ids: inventory.thread_ids | edited.map(&:topic_id),
          # Link previews of the member's threads, in other members' posts.
          addresses: traces.addresses,
          post_ids: rebuild_ids,
        }
      end

      def initialize(closure)
        @closure = closure
      end

      # The files go even if something else fails. Then the job fails too, and
      # Sidekiq starts it again for the rest.
      def run
        problem = nil
        begin
          catch_up if @closure.follow_up.present?
        rescue StandardError => e
          problem = e
        end
        Files.new(@closure).delete
        raise problem if problem
      end

      private

      def catch_up
        cross_off("topic_ids") do |ids|
          ids.each_slice(50) do |slice|
            ::Jobs.enqueue(:npn_index_emptied_threads, topic_ids: slice)
          end
        end
        cross_off("addresses") do |addresses|
          addresses.each do |address|
            Oneboxer.invalidate(address)
            InlineOneboxer.invalidate(address)
          end
        end
        cross_off("post_ids") do |ids|
          ids.each do |id|
            ::Jobs.enqueue(
              :process_post,
              post_id: id,
              cook: true,
              bypass_bump: true,
              skip_pull_hotlinked_images: true,
            )
          end
        end
        EditorsPicksGallery.clear_announcement_cache
        # It's rebuilt every night too.
        Recognition.rebuild!
      end

      # Does one part of the list, and crosses it off.
      def cross_off(part)
        yield @closure.follow_up[part] || []
        @closure.update!(follow_up: @closure.follow_up.except(part))
      end
    end
  end
end
