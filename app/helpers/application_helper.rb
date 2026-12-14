module ApplicationHelper
  include Pagy::Frontend

  def document_entry_path(document)
    if document.file_path.present?
      open_documents_path(file_path: document.file_path)
    else
      document_path(document)
    end
  end
end
