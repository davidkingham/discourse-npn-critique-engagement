# frozen_string_literal: true

class CreateNpnCritiqueYearEndGalleries < ActiveRecord::Migration[8.0]
  def change
    create_table :npn_critique_year_end_galleries do |t|
      t.integer :year, null: false
      t.integer :topic_id
      t.integer :user_id, null: false
      t.text :intro
      t.jsonb :categories, null: false, default: []
      t.datetime :published_at
      t.timestamps
    end

    add_index :npn_critique_year_end_galleries, :year, unique: true
  end
end
