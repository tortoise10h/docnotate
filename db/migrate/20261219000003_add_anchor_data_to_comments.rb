class AddAnchorDataToComments < ActiveRecord::Migration[8.1]
  def change
    add_column :comments, :anchor_data, :json
  end
end
