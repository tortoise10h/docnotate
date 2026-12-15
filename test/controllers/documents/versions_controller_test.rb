require "test_helper"

class Documents::VersionsControllerTest < ActionDispatch::IntegrationTest
  test "saves current version via turbo stream and updates button and saved versions list" do
    Dir.mktmpdir do |dir|
      file_path = File.join(dir, "guide.md")
      File.write(file_path, "# Guide\n\nInitial content.")
      document = Document.open(file_path)

      post document_versions_url(document), as: :turbo_stream

      assert_response :success
      assert_match %r{text/vnd.turbo-stream.html}, response.content_type
      assert_match "save_version_button_document_#{document.id}", response.body
      assert_match "saved_versions_document_#{document.id}", response.body
      assert document.current_version.reload.saved?
      assert_equal "# Guide\n\nInitial content.", document.current_version.raw_content
    end
  end

  test "saves current version via html and redirects to document" do
    Dir.mktmpdir do |dir|
      file_path = File.join(dir, "guide.org")
      File.write(file_path, "* Heading\n\nBody text.")
      document = Document.open(file_path)

      post document_versions_url(document)

      assert_redirected_to open_documents_path(file_path: document.file_path)
      assert document.current_version.reload.saved?
    end
  end

  test "shows saved markdown snapshot even after file on disk is updated" do
    Dir.mktmpdir do |dir|
      file_path = File.join(dir, "notes.md")
      File.write(file_path, "# Snapshot Title\n\nPreserved paragraph.")
      document = Document.open(file_path)
      v1 = document.current_version
      document.save_current_version!

      document.save_source_file!("# Changed Title\n\nNew paragraph.")

      get document_version_url(document, v1)

      assert_response :success
      assert_match "Snapshot Title", response.body
      assert_match "Preserved paragraph.", response.body
      assert_no_match "Changed Title", response.body
    end
  end

  test "shows saved html snapshot and serves its HtmlContent via version_id" do
    Dir.mktmpdir do |dir|
      file_path = File.join(dir, "report.html")
      File.write(file_path, "<h1>Snapshot HTML</h1>")
      document = Document.open(file_path)
      v1 = document.current_version
      document.save_current_version!

      File.write(file_path, "<h1>Latest HTML</h1>")
      File.utime(Time.now + 2, Time.now + 2, file_path)
      document = Document.open(file_path)

      get document_version_url(document, v1)
      assert_response :success
      assert_match "version_id=#{v1.id}", response.body

      get document_content_url(document, version_id: v1.id)
      assert_response :success
      assert_match "Snapshot HTML", response.body
      assert_no_match "Latest HTML", response.body
    end
  end

  test "returns not found for unsaved version" do
    Dir.mktmpdir do |dir|
      file_path = File.join(dir, "unsaved.md")
      File.write(file_path, "# Unsaved")
      document = Document.open(file_path)

      get document_version_url(document, document.current_version)

      assert_response :not_found
    end
  end

  test "restores saved version to disk and redirects to document" do
    Dir.mktmpdir do |dir|
      file_path = File.join(dir, "restore.md")
      File.write(file_path, "# Original")
      document = Document.open(file_path)
      v1 = document.current_version
      document.save_current_version!

      document.save_source_file!("# Modified")

      post restore_document_version_url(document, v1)

      assert_response :see_other
      assert_redirected_to open_documents_path(file_path: document.file_path)
      assert_equal "# Original", File.read(file_path)
      assert_equal "v3", document.reload.current_version.version
    end
  end

  test "renders save version action inside hub menu instead of top-level action bar" do
    Dir.mktmpdir do |dir|
      file_path = File.join(dir, "menu.md")
      File.write(file_path, "# Menu check")
      document = Document.open(file_path)

      get open_documents_url(file_path: document.file_path)

      assert_response :success
      assert_select ".document__actions .document__save-version", count: 0
      assert_select ".document__hub-actions .document__save-version button.document__hub-action-btn", text: /Save version v1/
    end
  end
end
