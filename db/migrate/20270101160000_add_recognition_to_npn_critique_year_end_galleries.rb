# frozen_string_literal: true

class AddRecognitionToNpnCritiqueYearEndGalleries < ActiveRecord::Migration[8.0]
  def change
    add_column :npn_critique_year_end_galleries, :recognition_user_id, :integer
    add_column :npn_critique_year_end_galleries, :recognition_text, :text
  end
end
