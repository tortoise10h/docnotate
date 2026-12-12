require "test_helper"

class BrowserFileOpenTest < ActionDispatch::IntegrationTest
  test "uploads browser file contents and opens the parsed document" do
    upload_browser_file("notes.md", "# Browser heading\n\nHello from contents")

    assert_response :created
    payload = JSON.parse(response.body)
    document = Document.find(payload["id"])

    assert_equal "/__docnotate_browser__/notes.md", document.file_path
    assert document.browser_file?
    assert_not document.exists_on_disk?
    assert_not document.editable_on_disk?
    assert_equal "markdown", document.file_type

    get payload["url"]

    assert_response :success
    assert_select ".document__title", "notes.md"
    assert_select ".document__content", /Browser heading/
    assert_select "#missing_file_modal", count: 0
    assert_select ".document__editor", /no local path/
    assert_select ".document[data-controller*='markdown-editor']", count: 0
  end

  test "reopening the same browser file name updates the same document" do
    upload_browser_file("notes.md", "# First version")
    document = Document.find_by!(file_path: "/__docnotate_browser__/notes.md")
    assert_equal "v1", document.current_version.version

    assert_no_difference "Document.count" do
      upload_browser_file("notes.md", "# Second version")
    end

    assert_response :created
    assert_equal "# Second version", document.reload.content
    assert_equal "v2", document.current_version.version
  end

  test "opens an uploaded org file as org content" do
    upload_browser_file("plan.org", "* TODO Plan", content_type: "text/org")

    assert_response :created
    document = Document.find(JSON.parse(response.body)["id"])
    assert_equal "org", document.file_type
    assert document.browser_file?
  end

  test "rejects unsupported browser uploads" do
    assert_no_difference "Document.count" do
      upload_browser_file("notes.txt", "plain text", content_type: "text/plain")
    end

    assert_response :unsupported_media_type
    assert_equal "Unsupported file type", JSON.parse(response.body)["error"]
  end

  test "rejects saving a browser document back to a guessed path" do
    upload_browser_file("notes.md", "# Original")
    document = Document.find_by!(file_path: "/__docnotate_browser__/notes.md")

    put document_source_files_path(document), params: { document: { content: "# Changed\n" } }

    assert_response :unprocessable_entity
    assert_equal "# Original", document.reload.content
  end

  test "renders the browser file picker fallback on the home page" do
    get root_path

    assert_response :success
    assert_select ".home[data-controller='file-sidebar browser-open']"
    assert_select "input[type=file][accept='.md,.markdown,.mdx,.html,.htm,.org']"
    assert_select "button", text: "Open file…"
  end

  private

  def upload_browser_file(filename, content, content_type: "text/markdown")
    file = Tempfile.new([ File.basename(filename, File.extname(filename)), File.extname(filename) ])
    file.binmode
    file.write(content)
    file.close

    uploaded = Rack::Test::UploadedFile.new(file.path, content_type, false, original_filename: filename)
    post upload_documents_path(format: :json), params: { file: uploaded }
  ensure
    file&.unlink
  end
end
