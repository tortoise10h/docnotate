require "application_system_test_case"

class PinsSystemTest < ApplicationSystemTestCase
  test "pins files from document header and all-files list, cycles and unpins from home stacked card" do
    file_one = Tempfile.new([ "pin-one", ".md" ])
    file_one.write("# First Pinned Doc")
    file_one.close

    file_two = Tempfile.new([ "pin-two", ".md" ])
    file_two.write("# Second Pinned Doc")
    file_two.close

    doc_one = Document.open(file_one.path)
    doc_two = Document.open(file_two.path)

    visit open_documents_path(file_path: doc_one.file_path)
    find("#pin_button_document_#{doc_one.id} button").click
    assert_selector "#pin_button_document_#{doc_one.id} button[aria-pressed='true']"

    visit documents_path
    row = find("#document_#{doc_two.id} .documents__row-display")
    row.hover
    find("#pin_button_document_#{doc_two.id} button").click
    assert_selector "#pin_button_document_#{doc_two.id} button[aria-pressed='true']"

    visit root_path
    assert_selector "#home_pinned_stack .pinned-stack__card[data-stack-position='0']", text: doc_two.display_name
    assert_selector "#home_pinned_stack .pinned-stack__card[data-stack-position='1']", visible: :all

    find("#home_pinned_stack .pinned-stack__card[data-stack-position='0'] .pinned-stack__next").click
    assert_selector "#home_pinned_stack .pinned-stack__card[data-stack-position='0']", text: doc_one.display_name

    find("#home_pinned_stack .pinned-stack__card[data-stack-position='0'] .pinned-stack__unpin").click
    assert_selector "#home_pinned_stack .pinned-stack__card[data-stack-position='0']", text: doc_two.display_name
    assert_selector "#home_pinned_stack .pinned-stack__card", count: 1

    find("#home_pinned_stack .pinned-stack__card[data-stack-position='0'] .pinned-stack__unpin").click
    assert_selector "#home_pinned_stack.pinned-stack--empty", visible: :hidden
  ensure
    file_one&.unlink if file_one && File.exist?(file_one.path)
    file_two&.unlink if file_two && File.exist?(file_two.path)
  end
end
