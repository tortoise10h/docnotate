class AddHighlightColorToComments < ActiveRecord::Migration[8.1]
  def change
    add_column :comments, :highlight_color, :string, default: "green", null: false
  end
end
