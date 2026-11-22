class CreatePins < ActiveRecord::Migration[8.1]
  def change
    create_table :pins do |t|
      t.string :pinnable_type, null: false
      t.integer :pinnable_id, null: false

      t.timestamps
    end

    add_index :pins, [ :pinnable_type, :pinnable_id ], unique: true
    add_index :pins, :created_at
  end
end
