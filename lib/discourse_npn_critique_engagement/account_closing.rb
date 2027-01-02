# frozen_string_literal: true

module DiscourseNpnCritiqueEngagement
  # Closes a member's account at their own request: their photographs, posts and
  # the conversations they started go for good, and what other members wrote in
  # public threads stays.
  #
  # An administrator first sees what would happen (Inventory, OthersPosts), ticks
  # what should be taken out of other members' posts, and types the username.
  # Closer then does all of it in one database transaction, and compares other
  # members' posts before and after (Comparison). Anything unexpected undoes
  # everything. The files come last (Files), because those can't be undone.
  #
  # Two rules keep other members' work safe:
  # - The first post of a public thread is never deleted, because the whole thread
  #   goes with it. It is emptied and given to the forum's own system account.
  # - Only a conversation that the member started, and that was never a public
  #   thread, is deleted whole.
  module AccountClosing
    # Nothing was changed. The reason is a key of
    # npn_critique_engagement.admin.close_account.reasons in client.en.yml.
    class Stop < StandardError
      attr_reader :reason

      def initialize(reason)
        @reason = reason.to_sym
        super("account closing stopped: #{reason}")
      end
    end

    LOG_TYPE = "npn_account_closed"

    # Why this account can't be closed here, or nil.
    def self.refusal(user, acting_user)
      return :not_admin if !acting_user&.admin?
      return :system_account if !user.human? || user.bot?
      return :own_account if user.id == acting_user.id
      return :staff_account if user.staff?
      nil
    end

    def self.check!(user, acting_user)
      reason = refusal(user, acting_user)
      raise Stop.new(reason) if reason
    end

    def self.same_name?(user, typed)
      typed.to_s.strip.delete_prefix("@").unicode_normalize.downcase ==
        user.username.unicode_normalize.downcase
    end

    # The names this member had on the forum, the present one first.
    def self.usernames(user)
      earlier =
        UserHistory.where(
          action: UserHistory.actions[:change_username],
          target_user_id: user.id,
        ).pluck(:previous_value)
      earlier = earlier.compact_blank.uniq - [user.username]
      [user.username, *earlier.reject { |name| somebody_elses?(name, user) }]
    end

    # Somebody else can have the name by now, or can have had it in the meantime.
    def self.somebody_elses?(name, user)
      return true if User.where(username_lower: User.normalize_username(name)).exists?

      renamed =
        UserHistory
          .where(action: UserHistory.actions[:change_username])
          .where.not(target_user_id: user.id)
          .where("lower(previous_value) = :name OR lower(new_value) = :name", name: name.downcase)
      deleted =
        UserHistory.where(action: UserHistory.actions[:delete_user]).where(
          "details ILIKE ?",
          "%\nusername: #{UserHistory.sanitize_sql_like(name)}\n%",
        )
      renamed.exists? || deleted.exists?
    end
    private_class_method :somebody_elses?
  end
end
