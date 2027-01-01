# frozen_string_literal: true

class AddWinnersNotifiedAtToNpnCritiqueYearEndGalleries < ActiveRecord::Migration[8.0]
  def up
    add_column :npn_critique_year_end_galleries, :winners_notified_at, :datetime

    # Years published before this were announced by hand, so don't message
    # those winners again.
    execute <<~SQL
      UPDATE npn_critique_year_end_galleries
      SET winners_notified_at = published_at
      WHERE published_at IS NOT NULL
    SQL
  end

  def down
    remove_column :npn_critique_year_end_galleries, :winners_notified_at
  end
end
