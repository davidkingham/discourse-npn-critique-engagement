# frozen_string_literal: true

module DiscourseNpnCritiqueEngagement
  module AccountClosing
    # The files behind a closed account: photographs, avatar, exports. They go
    # after everything else is final, because a deleted file can't come back when a
    # run is undone. A file that another member's post still shows stays.
    class Files
      # taken_out: the sha1 of each picture that was ticked, which can be somebody
      # else's edited version of the photograph.
      def self.ids_for(inventory, taken_out: [])
        user = inventory.user
        ids = Upload.by_users.where(user_id: user.id).pluck(:id)
        ids += Upload.where(sha1: taken_out).pluck(:id)
        ids += [user.uploaded_avatar_id, user.user_avatar&.gravatar_upload_id]
        ids += [user.user_avatar&.custom_upload_id]
        ids += [
          user.user_profile&.profile_background_upload_id,
          user.user_profile&.card_background_upload_id,
        ]
        ids += UserExport.where(user_id: user.id).pluck(:upload_id)
        # Pictures that the forum drew for sharing a thread, with its title.
        ids +=
          Topic
            .with_deleted
            .where(id: inventory.thread_ids + inventory.whole_topic_ids)
            .pluck(:og_image_upload_id)
        # Copies that the forum made of pictures from elsewhere.
        ids +=
          UploadReference
            .where(target_type: "Post", target_id: inventory.post_ids)
            .joins(:upload)
            .where(uploads: { user_id: ::Discourse::SYSTEM_USER_ID })
            .pluck(:upload_id)
        Upload.by_users.where(id: ids.compact.uniq).pluck(:id)
      end

      def initialize(closure)
        @closure = closure
      end

      BATCH = 50

      def delete
        DistributedMutex.synchronize(
          "npn-closed-account-files-#{@closure.id}",
          validity: 30.minutes,
        ) do
          @closure.reload
          failed = []
          left = ids
          # Saved now and then, so that a run that is cut off goes on from there.
          while left.any?
            batch = left.shift(BATCH)
            results = batch.index_with { |id| delete_file(id) }
            failed += batch.select { |id| results[id] == :failed }
            @closure.update!(
              file_ids: left + failed,
              result:
                @closure.result.merge(
                  "files_deleted" => count("files_deleted") + results.values.count(:deleted),
                  "files_kept" => count("files_kept") + results.values.count(:kept),
                ),
            )
          end

          @closure.update!(
            state: failed.any? ? "files" : "closed",
            result:
              @closure.result.merge(
                "files_failed" => failed.size,
                "late_posts" => Post.with_deleted.where(user_id: @closure.user_id).count,
              ),
          )
        end
      end

      private

      def delete_file(id)
        upload = Upload.find_by(id: id)
        return if upload.nil?

        if in_use?(upload)
          upload.update_columns(user_id: ::Discourse::SYSTEM_USER_ID) if theirs?(upload)
          :kept
        else
          upload.destroy!
          :deleted
        end
      rescue StandardError => e
        ::Discourse.warn_exception(e, message: "NPN account closing: a file wasn't deleted")
        :failed
      end

      def count(key)
        @closure.result[key].to_i
      end

      # Together with a file that came in while the account was being closed.
      def ids
        @closure.file_ids | Upload.by_users.where(user_id: @closure.user_id).pluck(:id)
      end

      def theirs?(upload)
        upload.user_id == @closure.user_id
      end

      # The questions that Discourse's own clean-up asks (Jobs::CleanUpUploads).
      def in_use?(upload)
        return true if UploadReference.exists?(upload_id: upload.id)
        # The same file, which somebody else uploaded too.
        if UserUpload
             .where(upload_id: upload.id)
             .where.not(user_id: [@closure.user_id, upload.user_id])
             .exists?
          return true
        end

        unused = Upload.where(id: upload.id)
        Upload.unused_callbacks&.each { |callback| unused = callback.call(unused) }
        return true if !unused.exists?
        !!Upload.in_use_callbacks&.any? { |callback| callback.call(upload) }
      end
    end
  end
end
