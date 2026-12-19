require "test_helper"

class Documents::FileTypeableTest < ActiveSupport::TestCase
  test "maps html and htm extensions to the html file type" do
    assert_equal "html", Document.file_type_from_path("/notes/report.html")
    assert_equal "html", Document.file_type_from_path("/notes/REPORT.HTM")
  end

  test "maps org extension to the org file type" do
    assert_equal "org", Document.file_type_from_path("/notes/report.org")
    assert_equal "org", Document.file_type_from_path("/notes/REPORT.ORG")
    assert Document.org_file?("/notes/report.org")
    assert Document.new(file_type: "org").org?
  end

  test "maps pdf extension to the pdf file type and supports it" do
    assert_equal "pdf", Document.file_type_from_path("/notes/report.pdf")
    assert_equal "pdf", Document.file_type_from_path("/notes/REPORT.PDF")
    assert Document.pdf_file?("file:///notes/report.pdf")
    assert Document.supported_file?("/notes/report.pdf")
    assert_not Document.new(file_type: "pdf").editable?
  end

  test "supports markdown, html, org, and pdf files but not other types" do
    assert Document.supported_file?("/notes/plan.md")
    assert Document.supported_file?("/notes/page.html")
    assert Document.supported_file?("/notes/todo.org")
    assert Document.supported_file?("file:///notes/todo.org#section")
    assert_equal "org", Document.file_type_from_path("file:///notes/todo.org")
    assert_not Document.supported_file?("/notes/notes.txt")
    assert_not Document.supported_file?("/notes/archive.zip")
  end
end
