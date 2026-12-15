# frozen_string_literal: true

class CreateNpnCritiqueYearEndTables < ActiveRecord::Migration[8.0]
  def change
    create_table :npn_critique_year_end_entries do |t|
      t.integer :year, null: false
      t.string :category, null: false
      t.integer :topic_id, null: false
      t.integer :user_id, null: false
      t.integer :rank
      t.integer :place
      t.string :note, limit: 500
      t.timestamps
    end

    add_index :npn_critique_year_end_entries, %i[year category topic_id], unique: true
    add_index :npn_critique_year_end_entries, %i[year category rank]

    create_table :npn_critique_year_end_statuses do |t|
      t.integer :year, null: false
      t.string :category, null: false
      t.integer :user_id, null: false
      t.datetime :submitted_at, null: false
      t.timestamps
    end

    add_index :npn_critique_year_end_statuses, %i[year category], unique: true
  end
end
