class MakeDocumentsContentNullable < ActiveRecord::Migration[8.1]
  def change
    change_column_null :documents, :content, true
  end
end
