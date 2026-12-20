# frozen_string_literal: true

module PdfViewerHelper
  PDFJS_VERSION = "6.5.438"
  PDFJS_BASE_PATH = "/pdfjs/v#{PDFJS_VERSION}"

  def pdf_viewer_data_attributes(url:, document_id: nil, metadata_url: nil, readonly: false)
    attrs = {
      pdf_viewer_url_value: url,
      pdf_viewer_worker_src_value: "#{PDFJS_BASE_PATH}/pdf.worker.min.mjs",
      pdf_viewer_c_map_url_value: "#{PDFJS_BASE_PATH}/cmaps/",
      pdf_viewer_standard_font_data_url_value: "#{PDFJS_BASE_PATH}/standard_fonts/",
      pdf_viewer_wasm_url_value: "#{PDFJS_BASE_PATH}/wasm/",
      pdf_viewer_icc_url_value: "#{PDFJS_BASE_PATH}/iccs/"
    }
    attrs[:pdf_viewer_document_id_value] = document_id if document_id
    attrs[:pdf_viewer_metadata_url_value] = metadata_url if metadata_url
    attrs[:pdf_viewer_readonly_value] = true if readonly
    attrs
  end
end
