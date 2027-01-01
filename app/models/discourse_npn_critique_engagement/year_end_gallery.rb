# frozen_string_literal: true

module DiscourseNpnCritiqueEngagement
  # One year's page in the Editors' Picks gallery. Only admins see it until
  # published_at is set. Years announced before this plugin kept places live
  # in config/editors_picks_archive.json instead.
  class YearEndGallery < ActiveRecord::Base
    self.table_name = "npn_critique_year_end_galleries"

    INTRO_MAX_LENGTH = 5000

    belongs_to :topic
    belongs_to :user

    scope :published, -> { where.not(published_at: nil) }

    validates :year, presence: true, uniqueness: true
    validates :intro, length: { maximum: INTRO_MAX_LENGTH }

    after_commit { EditorsPicksGallery.clear_announcement_cache }

    def published?
      published_at.present?
    end

    # The winners are copied onto the page rather than read from the places
    # each time, so later changes to the award categories or a member's topic
    # title can't rewrite a past year.
    def snapshot!
      update!(categories: EditorsPicksGallery.categories_from_places(year))
    end
  end
end

# == Schema Information
#
# Table name: npn_critique_year_end_galleries
#
#  id           :bigint           not null, primary key
#  categories   :jsonb            not null
#  intro        :text
#  published_at :datetime
#  year         :integer          not null
#  created_at   :datetime         not null
#  updated_at   :datetime         not null
#  topic_id     :integer
#  user_id      :integer          not null
#
# Indexes
#
#  index_npn_critique_year_end_galleries_on_year  (year) UNIQUE
#
