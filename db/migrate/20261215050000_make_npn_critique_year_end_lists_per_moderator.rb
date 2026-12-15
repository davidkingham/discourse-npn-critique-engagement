# frozen_string_literal: true

# Year-end shortlists move from one shared list per category to one list per
# moderator, and the final award places move to their own table, since a
# place belongs to the image, not to any one moderator's list.
class MakeNpnCritiqueYearEndListsPerModerator < ActiveRecord::Migration[8.0]
  def up
    create_table :npn_critique_year_end_places do |t|
      t.integer :year, null: false
      t.string :category, null: false
      t.integer :topic_id, null: false
      t.integer :place, null: false
      t.integer :user_id, null: false
      t.timestamps
    end

    add_index :npn_critique_year_end_places, %i[year category topic_id], unique: true
    add_index :npn_critique_year_end_places, %i[year category place], unique: true

    execute <<~SQL
      INSERT INTO npn_critique_year_end_places (year, category, topic_id, place, user_id, created_at, updated_at)
      SELECT DISTINCT ON (year, category, place) year, category, topic_id, place, user_id, updated_at, updated_at
      FROM npn_critique_year_end_entries
      WHERE place IS NOT NULL
      ORDER BY year, category, place, updated_at DESC
    SQL

    remove_index :npn_critique_year_end_entries, %i[year category topic_id]
    add_index :npn_critique_year_end_entries,
              %i[year category user_id topic_id],
              unique: true,
              name: "idx_npn_year_end_entries_on_user_list"

    remove_index :npn_critique_year_end_statuses, %i[year category]
    add_index :npn_critique_year_end_statuses,
              %i[year category user_id],
              unique: true,
              name: "idx_npn_year_end_statuses_on_user_list"
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
