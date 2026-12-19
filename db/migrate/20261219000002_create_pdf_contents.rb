class CreatePdfContents < ActiveRecord::Migration[8.1]
  def change
    create_table :pdf_contents do |t|
      t.string :sha256, null: false
      t.integer :page_count
      t.timestamps
    end
  end
end
