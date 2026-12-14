class AddSnapshotFieldsToDocumentVersions < ActiveRecord::Migration[8.1]
  def change
    add_column :document_versions, :saved_at, :datetime
    add_column :document_versions, :raw_content, :text
    add_index :document_versions, [ :document_id, :saved_at ]
  end
end
