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
    belongs_to :recognition_user, class_name: "User"

    scope :published, -> { where.not(published_at: nil) }

    validates :year, presence: true, uniqueness: true
    validates :intro, length: { maximum: INTRO_MAX_LENGTH }
    validates :recognition_text, length: { maximum: INTRO_MAX_LENGTH }

    after_commit { EditorsPicksGallery.clear_announcement_cache }

    def published?
      published_at.present?
    end

    # The year's Nature Photographer of the Year, in the shape the archive
    # uses, or nil when none is set.
    def recognition
      return nil if recognition_user.nil? || recognition_text.blank?

      {
        "heading" => I18n.t("npn_critique_engagement.year_end.recognition_heading"),
        "photographer" => recognition_user.name.presence || recognition_user.username,
        "username" => recognition_user.username,
        "text" => recognition_text.split(/\n\s*\n/).map(&:strip).compact_blank,
        "images" => EditorsPicksGallery.recognition_images(year, recognition_user),
      }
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
#  id                  :bigint           not null, primary key
#  categories          :jsonb            not null
#  intro               :text
#  published_at        :datetime
#  recognition_text    :text
#  year                :integer          not null
#  created_at          :datetime         not null
#  updated_at          :datetime         not null
#  recognition_user_id :integer
#  winners_notified_at :datetime
#  topic_id            :integer
#  user_id             :integer          not null
#
# Indexes
#
#  index_npn_critique_year_end_galleries_on_year  (year) UNIQUE
#
