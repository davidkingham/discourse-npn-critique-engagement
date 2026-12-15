# frozen_string_literal: true

module DiscourseNpnCritiqueEngagement
  # One editors' pick on one moderator's year-end shortlist for a category.
  # A row with no rank is a "possible" they starred while going through the
  # year; a rank puts it in their ranked top list. Each moderator keeps their
  # own list; the admin overview combines them.
  class YearEndEntry < ActiveRecord::Base
    self.table_name = "npn_critique_year_end_entries"
    # Final places moved to YearEndPlace; the old column is unused.
    self.ignored_columns = ["place"]

    NOTE_MAX_LENGTH = 500

    belongs_to :topic
    belongs_to :user

    validates :year, :category, presence: true
    validates :note, length: { maximum: NOTE_MAX_LENGTH }

    scope :for_category, ->(year, category) { where(year: year, category: category) }
    scope :for_list,
          ->(year, category, user) { where(year: year, category: category, user_id: user.id) }
    scope :ranked, -> { where.not(rank: nil).order(:rank) }
  end
end

# == Schema Information
#
# Table name: npn_critique_year_end_entries
#
#  id         :bigint           not null, primary key
#  category   :string           not null
#  note       :string(500)
#  place      :integer
#  rank       :integer
#  year       :integer          not null
#  created_at :datetime         not null
#  updated_at :datetime         not null
#  topic_id   :integer          not null
#  user_id    :integer          not null
#
# Indexes
#
#  idx_npn_year_end_entries_on_user_list  (year,category,user_id,topic_id) UNIQUE
#  idx_on_year_category_rank_09e7c4573d   (year,category,rank)
#
