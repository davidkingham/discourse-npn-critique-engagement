# frozen_string_literal: true

module AccountClosingHelpers
  def closures
    DiscourseNpnCritiqueEngagement::AccountClosure
  end

  def preview_of(user)
    DiscourseNpnCritiqueEngagement::AccountClosing::Preview.new(user).as_json
  end

  def write(user, topic, raw, **args)
    PostCreator.create!(user, topic_id: topic.id, raw: raw, skip_validations: true, **args)
  end

  def start_thread(user, title, raw, **args)
    PostCreator.create!(user, title: title, raw: raw, skip_validations: true, **args).topic
  end

  def start_conversation(user, title, raw, to:)
    start_thread(
      user,
      title,
      raw,
      archetype: Archetype.private_message,
      target_usernames: Array(to).map(&:username).join(","),
    )
  end

  # What staff do with "Change owner" in a thread.
  def give(post, user)
    PostOwnerChanger.new(
      post_ids: [post.id],
      topic_id: post.topic_id,
      new_owner: user,
      acting_user: admin,
    ).change_owner!
    post.reload
  end

  # A file, with its real fingerprint in the database.
  def image(user, color)
    Fabricate(:image_upload, user: user, color: color).tap(&:save!)
  end

  def show(uploads, post)
    UploadReference.ensure_exist!(upload_ids: Array(uploads).map(&:id), target: post)
  end

  # Presses the button: what the page sends after an administrator has looked.
  def close_account(user, admin, choose: [])
    preview = preview_of(user)
    chosen =
      choose == :all ? preview[:others_posts].flat_map { |p| p[:places].map { _1[:key] } } : choose
    closure =
      closures.start!(user: user, acting_user: admin, digest: preview[:digest], chosen: chosen)
    Jobs::NpnCloseAccount.new.execute(closure_id: closure.id, attempt: closure.attempt)
    closure.reload
  end

  # Everything that may not change in posts that aren't the member's.
  def snapshot(except:)
    Post
      .with_deleted
      .where.not(id: except)
      .order(:id)
      .pluck(
        :id,
        :topic_id,
        :post_number,
        :user_id,
        :raw,
        :created_at,
        :updated_at,
        :version,
        :deleted_at,
      )
  end
end
