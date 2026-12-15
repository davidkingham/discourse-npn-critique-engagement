# frozen_string_literal: true

module DiscourseNpnCritiqueEngagement
  # A moderator marking their year-end list for a category as done, so the
  # overview can tell a finished list from one still in progress.
  class YearEndStatus < ActiveRecord::Base
    self.table_name = "npn_critique_year_end_statuses"

    belongs_to :user

    validates :year, :category, :submitted_at, presence: true
  end
end

# == Schema Information
#
# Table name: npn_critique_year_end_statuses
#
#  id           :bigint           not null, primary key
#  category     :string           not null
#  submitted_at :datetime         not null
#  year         :integer          not null
#  created_at   :datetime         not null
#  updated_at   :datetime         not null
#  user_id      :integer          not null
#
# Indexes
#
#  idx_npn_year_end_statuses_on_user_list  (year,category,user_id) UNIQUE
#
