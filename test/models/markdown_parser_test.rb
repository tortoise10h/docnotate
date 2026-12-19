require "test_helper"

class MarkdownParserTest < ActiveSupport::TestCase
  test "recognizes table rows and cells with positional metadata" do
    nodes = MarkdownParser.new(
      document_version_id: 1,
      content: "| Name | Age |\n| --- | --- |\n| Ada | 36 |\n"
    ).parse

    table = nodes.find { |node| node[:node_type] == "table" }
    rows = nodes.select { |node| node[:node_type] == "table_row" }
    cells = nodes.select { |node| node[:node_type] == "table_cell" }

    assert table[:node_id].start_with?("block-")
    assert_equal 2, rows.size
    assert_equal [ 0, 1 ], rows.map { |row| row[:meta]["row_index"] }
    assert_equal 4, cells.size
    assert_equal [ 0, 1, 0, 1 ], cells.map { |cell| cell[:meta]["cell_index"] }
    assert_equal [ true, true, false, false ], cells.map { |cell| cell[:meta]["is_header"] }
    assert cells.all? { |cell| cell[:node_id].start_with?("block-") }
  end

  test "stores image url, title, and plain alt text without a block id" do
    nodes = MarkdownParser.new(
      document_version_id: 1,
      content: "![System diagram](images/flow.png \"Architecture\")\n"
    ).parse

    paragraph = nodes.find { |node| node[:node_type] == "paragraph" }
    image = nodes.find { |node| node[:node_type] == "image" }

    assert paragraph[:node_id].start_with?("block-")
    assert_equal paragraph[:id], image[:parent_id]
    assert_nil image[:node_id]
    assert_equal "images/flow.png", image[:meta]["url"]
    assert_equal "Architecture", image[:meta]["title"]
    assert_equal "System diagram", image[:meta]["alt"]
  end

  test "captures the fence language on code blocks" do
    nodes = MarkdownParser.new(
      document_version_id: 1,
      content: "```mermaid\nflowchart TD\n  A --> B\n```\n"
    ).parse

    code_block = nodes.find { |node| node[:node_type] == "code_block" }

    assert_equal "mermaid", code_block[:meta]["language"]
    assert code_block[:node_id].start_with?("block-")
  end
end
