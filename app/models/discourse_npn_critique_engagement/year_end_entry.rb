# frozen_string_literal: true

module DiscourseNpnCritiqueEngagement
  # One editors' pick on a category's year-end shortlist. A row with no rank
  # is a "possible" a moderator starred while going through the year; a rank
  # puts it in the category's ranked top list. The category's moderators
  # share one list, and user_id remembers who last touched the row. place
  # (1-3) is the final award, set by an admin on the overview.
  class YearEndEntry < ActiveRecord::Base
    self.table_name = "npn_critique_year_end_entries"

    NOTE_MAX_LENGTH = 500

    belongs_to :topic
    belongs_to :user

    validates :year, :category, presence: true
    validates :note, length: { maximum: NOTE_MAX_LENGTH }
    validates :place, inclusion: { in: [1, 2, 3] }, allow_nil: true

    scope :for_category, ->(year, category) { where(year: year, category: category) }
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
#  idx_on_year_category_rank                            (year,category,rank)
#  index_npn_critique_year_end_entries_on_year_category_topic_id  (year,category,topic_id) UNIQUE
#
