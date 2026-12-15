# frozen_string_literal: true

module DiscourseNpnCritiqueEngagement
  # A final year-end award: First, Second, or Third in a category. One image
  # per place per category, set by an admin from the moderators' lists.
  class YearEndPlace < ActiveRecord::Base
    self.table_name = "npn_critique_year_end_places"

    belongs_to :topic
    belongs_to :user

    validates :year, :category, presence: true
    validates :place, inclusion: { in: [1, 2, 3] }
  end
end

# == Schema Information
#
# Table name: npn_critique_year_end_places
#
#  id         :bigint           not null, primary key
#  category   :string           not null
#  place      :integer          not null
#  year       :integer          not null
#  created_at :datetime         not null
#  updated_at :datetime         not null
#  topic_id   :integer          not null
#  user_id    :integer          not null
#
# Indexes
#
#  idx_on_year_category_place_69ef950f07     (year,category,place) UNIQUE
#  idx_on_year_category_topic_id_e091cc11ee  (year,category,topic_id) UNIQUE
#
