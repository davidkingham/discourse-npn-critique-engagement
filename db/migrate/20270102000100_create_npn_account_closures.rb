# frozen_string_literal: true

class CreateNpnAccountClosures < ActiveRecord::Migration[8.0]
  def change
    create_table :npn_account_closures do |t|
      t.integer :user_id, null: false
      t.integer :acting_user_id, null: false
      t.string :state, null: false, default: "waiting"
      t.integer :attempt, null: false, default: 1
      t.string :digest
      t.jsonb :chosen, null: false, default: []
      t.jsonb :file_ids, null: false, default: []
      t.jsonb :follow_up, null: false, default: {}
      t.jsonb :result, null: false, default: {}
      t.string :reason
      t.datetime :closed_at
      t.timestamps
    end

    add_index :npn_account_closures, :user_id, unique: true
  end
end
