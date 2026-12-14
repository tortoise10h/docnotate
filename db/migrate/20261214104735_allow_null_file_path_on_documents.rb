class AllowNullFilePathOnDocuments < ActiveRecord::Migration[8.1]
  def change
    change_column_null :documents, :file_path, true
  end
end
