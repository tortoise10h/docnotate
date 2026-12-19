module Documents
  module PdfAssets
    VERSION = "6.5.438"
    BASE_PATH = "/pdfjs/v#{VERSION}"

    WORKER_SRC = "#{BASE_PATH}/pdf.worker.min.mjs"
    CMAP_URL = "#{BASE_PATH}/cmaps/"
    STANDARD_FONT_DATA_URL = "#{BASE_PATH}/standard_fonts/"
    WASM_URL = "#{BASE_PATH}/wasm/"
    ICC_URL = "#{BASE_PATH}/iccs/"
  end
end
