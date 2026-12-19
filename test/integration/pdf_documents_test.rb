require "test_helper"

class PdfDocumentsTest < ActionDispatch::IntegrationTest
  test "serves pdf bytes inline with safe headers and etag" do
    Dir.mktmpdir do |dir|
      file_path = File.join(dir, "report.pdf")
      File.binwrite(file_path, "%PDF-1.4 pdf bytes")
      document = Document.open(file_path)

      get document_content_path(document)

      assert_response :success
      assert_equal "application/pdf", response.media_type
      assert_match(/inline/, response.headers["Content-Disposition"])
      assert_equal "sandbox", response.headers["Content-Security-Policy"]
      assert_equal "nosniff", response.headers["X-Content-Type-Options"]
      etag = response.headers["ETag"]
      assert etag.present?

      get document_content_path(document), headers: { "If-None-Match" => etag }
      assert_response :not_modified

      File.delete(file_path)
      get document_content_path(document)
      assert_response :not_found
    end
  end

  test "serves a saved pdf version snapshot after the file changes" do
    Dir.mktmpdir do |dir|
      file_path = File.join(dir, "snapshot.pdf")
      File.binwrite(file_path, "%PDF-1.4 first snapshot")
      document = Document.open(file_path)
      v1 = document.current_version
      assert document.save_current_version!

      File.binwrite(file_path, "%PDF-1.4 second version bytes")
      File.utime(Time.now + 5, Time.now + 5, file_path)
      document = Document.open(file_path)

      get document_content_path(document, version_id: v1.id)
      assert_response :success
      assert_includes response.body, "first snapshot"

      get document_content_path(document)
      assert_response :success
      assert_includes response.body, "second version bytes"
    end
  end

  test "stores pdf page count metadata" do
    Dir.mktmpdir do |dir|
      file_path = File.join(dir, "pages.pdf")
      File.binwrite(file_path, "%PDF-1.4 pages")
      document = Document.open(file_path)

      patch document_pdf_metadata_path(document), params: { page_count: 12 }, as: :json

      assert_response :no_content
      assert_equal 12, document.current_version.content.reload.page_count
    end
  end
end
