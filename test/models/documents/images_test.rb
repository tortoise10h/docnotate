require "test_helper"

class Documents::ImagesTest < ActiveSupport::TestCase
  setup do
    @root = File.realpath(Dir.mktmpdir)
    @dir = File.join(@root, "doc")
    Dir.mkdir(@dir)
    @file = File.join(@dir, "guide.md")
    File.write(@file, "# Guide")
    @document = Document.create!(file_path: @file, content: "# Guide", file_type: "markdown")

    File.binwrite(File.join(@dir, "diagram.png"), "PNG")
    FileUtils.mkdir_p(File.join(@dir, "images"))
    File.binwrite(File.join(@dir, "images", "flow.webp"), "WEBP")
    File.write(File.join(@dir, "notes.txt"), "text")
    File.binwrite(File.join(@root, "outside.png"), "OUTSIDE")
    File.binwrite(File.join(@dir, ".secret.png"), "SECRET")
    FileUtils.mkdir_p(File.join(@dir, ".hidden"))
    File.binwrite(File.join(@dir, ".hidden", "chart.png"), "CHART")
    File.symlink(File.join(@root, "outside.png"), File.join(@dir, "linked.png"))
  end

  teardown do
    FileUtils.remove_entry(@root) if @root && Dir.exist?(@root)
  end

  test "resolves relative, subfolder, query-string, file, and in-folder absolute paths" do
    relative = @document.image_reference("diagram.png")
    assert relative.local?
    assert_equal "diagram.png", relative.asset_path
    assert_nil relative.src

    nested = @document.image_reference("images/flow.webp")
    assert nested.local?
    assert_equal "images/flow.webp", nested.asset_path

    query = @document.image_reference("diagram.png?size=large#top")
    assert query.local?
    assert_equal "diagram.png", query.asset_path

    absolute = @document.image_reference(File.join(@dir, "diagram.png"))
    assert absolute.local?
    assert_equal "diagram.png", absolute.asset_path

    file_relative = @document.image_reference("file:images/flow.webp")
    assert file_relative.local?
    assert_equal "images/flow.webp", file_relative.asset_path

    file_absolute = @document.image_reference("file://#{File.join(@dir, "diagram.png")}")
    assert file_absolute.local?
    assert_equal "diagram.png", file_absolute.asset_path

    file_localhost = @document.image_reference("file://localhost#{File.join(@dir, "diagram.png")}")
    assert file_localhost.local?
    assert_equal "diagram.png", file_localhost.asset_path
  end

  test "reports missing files inside the document folder" do
    missing = @document.image_reference("missing.png")
    assert missing.missing?
    assert_equal :not_found, missing.reason

    nested_missing = @document.image_reference("images/missing.png")
    assert nested_missing.missing?
  end

  test "blocks traversal, outside absolute paths, symlink escapes, and remote file hosts" do
    [
      "../outside.png",
      File.join(@root, "outside.png"),
      "file:#{File.join(@root, "outside.png")}",
      "file:///etc/passwd.png",
      "../not-there.png",
      "linked.png",
      "file://server/share/diagram.png"
    ].each do |reference|
      image = @document.image_reference(reference)
      assert image.blocked?, "Expected #{reference.inspect} to be blocked, got #{image.kind}/#{image.reason}"
    end
  end

  test "blocks dotfiles, hidden folders, non-image files, and unsupported schemes" do
    {
      ".secret.png" => :dotfile,
      ".hidden/chart.png" => :dotfile,
      "notes.txt" => :unsupported_type
    }.each do |reference, reason|
      image = @document.image_reference(reference)
      assert image.blocked?, "Expected #{reference.inspect} to be blocked"
      assert_equal reason, image.reason
    end

    [
      "//example.com/a.png",
      "data:image/png;base64,AAAA",
      "javascript:alert(1)",
      "ftp://example.com/a.png",
      "~/diagram.png",
      ""
    ].each do |reference|
      assert @document.image_reference(reference).blocked?, "Expected #{reference.inspect} to be blocked"
    end
  end

  test "accepts http and https images as remote references" do
    http = @document.image_reference("http://example.com/a.png")
    assert http.remote?
    assert_equal "http://example.com/a.png", http.src

    https = @document.image_reference("HTTPS://example.com/a.png")
    assert https.remote?
    assert_equal "HTTPS://example.com/a.png", https.src
  end
end
