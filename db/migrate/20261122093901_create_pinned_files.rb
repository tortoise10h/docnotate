class CreatePinnedFiles < ActiveRecord::Migration[8.1]
  def change
    create_table :pinned_files do |t|
      t.references :document, null: false, foreign_key: true, index: { unique: true }

      t.timestamps
    end
  end
end
