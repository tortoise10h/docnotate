# frozen_string_literal: true

require "application_system_test_case"
require "tmpdir"

class DirNavSystemTest < ApplicationSystemTestCase
  setup do
    @root_dir = Dir.mktmpdir("dir_nav_test")
    @sub_dir = File.join(@root_dir, "docs")
    FileUtils.mkdir_p(@sub_dir)
    @nested_file = File.join(@sub_dir, "guide.md")
    File.write(@nested_file, "# Guide\n\nNested content.")
    @unsupported_file = File.join(@root_dir, "notes.txt")
    File.write(@unsupported_file, "plain text")
  end

  teardown do
    FileUtils.rm_rf(@root_dir)
  end

  test "autocompletes current directory, zooms into directory keeping focus, and opens file" do
    visit root_path

    # Open the Files sidebar and load our test directory inside the frame
    find("[data-file-sidebar-target='toggle']").click
    assert_selector "#home_sidebar", visible: true
    assert_selector ".file-tree__nav-input", visible: true

    page.execute_script(<<~JS)
      const frame = document.getElementById("home_sidebar_tree");
      frame.src = #{filesystem_path(path: @root_dir, frame_id: "home_sidebar_tree").to_json};
    JS

    assert_selector ".file-tree__name", text: "docs"
    assert_selector ".file-tree__name", text: "notes.txt"

    # Pressing Cmd+/ (or Ctrl+/ on non-Mac) focuses the directory navigation input
    page.execute_script("document.activeElement.blur()")
    send_dir_nav_shortcut
    assert_equal "file-tree__nav-input", page.evaluate_script("document.activeElement.className")

    # Typing matches only current directory entries (not nested guide.md)
    input = find(".file-tree__nav-input")
    input.fill_in with: "guide"
    assert_selector ".file-tree__nav-empty", text: 'No matches for "guide"'

    # Escape closes dropdown without closing the sidebar
    input.send_keys(:escape)
    assert_no_selector ".file-tree__nav-dropdown", visible: true
    assert_selector "#home_sidebar", visible: true

    # Unsupported file cannot be navigated to
    input.fill_in with: "notes"
    assert_selector ".file-tree__nav-option--disabled", text: /notes\.txt/
    input.send_keys(:enter)
    assert_current_path root_path

    # Selecting directory zooms in, clears input, and keeps focus ready for nested typing
    input.fill_in with: "doc"
    assert_selector ".file-tree__nav-option", text: /docs/
    input.send_keys(:enter)

    assert_selector ".file-tree__breadcrumb-item--current", text: "docs"
    assert_selector ".file-tree__name", text: "guide.md"
    assert_equal "", find(".file-tree__nav-input").value
    assert_equal "file-tree__nav-input", page.evaluate_script("document.activeElement.className")

    # Immediately type to find and open the nested file
    find(".file-tree__nav-input").send_keys("guide")
    assert_selector ".file-tree__nav-option", text: /guide\.md/
    find(".file-tree__nav-input").send_keys(:enter)

    assert_selector ".document__title", text: "guide"
  end

  private

  def send_dir_nav_shortcut
    modifier = RbConfig::CONFIG["host_os"] =~ /darwin/ ? :meta : :control
    find("body").send_keys([ modifier, "/" ])
  end
end
