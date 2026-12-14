require "test_helper"

class DocumentVersionTest < ActiveSupport::TestCase
  test "current_version returns the explicitly assigned version" do
    document = Document.create!(
      file_path: "/tmp/doc.md",
      content: "# Hello",
      file_type: "markdown"
    )
    document.parse_ast_and_save!(metadata: Documents::AstParseable::ParseMetadata.new(size: 100, last_modified_at: 1.day.ago))
    first_version = document.current_version
    document.document_versions.create!(version: "v2", size: 100, last_modified_at: Time.current)
    second_version = document.document_versions.order(:created_at).last
    document.update_column(:current_version_id, second_version.id)
    document.association(:current_version).reset

    assert_equal second_version, document.current_version
    assert_equal first_version, document.document_versions.order(:created_at).first
  end

  test "save_current_version! preserves raw_content and document_nodes across subsequent file updates" do
    Dir.mktmpdir do |dir|
      file_path = File.join(dir, "notes.md")
      File.write(file_path, "# First version\n\nOriginal body.")
      document = Document.open(file_path)
      v1 = document.current_version

      assert document.save_current_version!
      assert_not document.save_current_version!
      assert v1.reload.saved?
      assert_equal "# First version\n\nOriginal body.", v1.raw_content
      v1_node_count = v1.document_nodes.count
      assert v1_node_count > 0

      document.save_source_file!("# Second version\n\nUpdated body.")
      v2 = document.reload.current_version

      assert_equal "v2", v2.version
      assert_equal "# First version\n\nOriginal body.", v1.reload.raw_content
      assert_equal v1_node_count, v1.document_nodes.count

      # Unsaved v2 still drops its nodes when v3 is parsed.
      document.save_source_file!("# Third version\n\nNewest body.")
      assert_equal 0, v2.reload.document_nodes.count
      assert_equal v1_node_count, v1.reload.document_nodes.count
    end
  end

  test "save_current_version! preserves HtmlContent across subsequent HTML updates" do
    Dir.mktmpdir do |dir|
      file_path = File.join(dir, "page.html")
      File.write(file_path, "<h1>Original HTML</h1>")
      document = Document.open(file_path)
      v1 = document.current_version

      assert document.save_current_version!

      File.write(file_path, "<h1>Updated HTML</h1>")
      File.utime(Time.now + 2, Time.now + 2, file_path)
      document = Document.open(file_path)

      assert_equal "v2", document.current_version.version
      assert_equal "<h1>Original HTML</h1>", v1.reload.raw_content
      assert_match(/Original HTML/, v1.content.annotated_html)
      assert_match(/Updated HTML/, document.current_version.content.annotated_html)
    end
  end

  test "restore_version! writes saved snapshot back to disk and creates a new version" do
    Dir.mktmpdir do |dir|
      file_path = File.join(dir, "restore.md")
      File.write(file_path, "# V1 content")
      document = Document.open(file_path)
      v1 = document.current_version
      document.save_current_version!

      document.save_source_file!("# V2 content")
      assert_equal "# V2 content", File.read(file_path)

      assert document.restore_version!(v1)
      assert_equal "# V1 content", File.read(file_path)
      assert_equal "# V1 content", document.reload.content
      assert_equal "v3", document.current_version.version
    end
  end
end
