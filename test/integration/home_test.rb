require "test_helper"

class HomeTest < ActionDispatch::IntegrationTest
  test "renders the settings button" do
    get root_path

    assert_response :success
    assert_select "nav.bottom-nav .bottom-nav__zone--right .home-settings__button"
  end

  test "renders the file browser button beside the file input without loading file tree initially" do
    original_scan = Filesystem::DirectoryScanner.method(:scan)
    scanned = false
    Filesystem::DirectoryScanner.define_singleton_method(:scan) do |*args|
      scanned = true
      original_scan.call(*args)
    end

    begin
      get root_path
    ensure
      Filesystem::DirectoryScanner.define_singleton_method(:scan, original_scan)
    end

    assert_response :success
    assert_not scanned, "Filesystem::DirectoryScanner.scan should not be called on home page load"
    assert_select ".home__input-group button.home__file-tree-button[aria-label='Browse files']"
    assert_select ".home__input-group button.home__file-tree-button[data-tooltip='Browse files (⌘B)']"
    assert_select "aside.file-sidebar#home_sidebar[hidden]"
    assert_select "turbo-frame#home_sidebar_tree"
    assert_select "turbo-frame#home_sidebar_tree[src]", count: 0
  end

  test "renders empty hidden pinned stack when no files are pinned" do
    get root_path

    assert_response :success
    assert_select "#home_pinned_stack.pinned-stack--empty[hidden]"
    assert_select ".pinned-stack__card", count: 0
  end

  test "renders pinned cards on home page only and handles missing-on-disk files" do
    file = Tempfile.new([ "home-pin", ".md" ])
    file.write("# Home Pin")
    file.close
    document = Document.open(file.path)
    pin = Pin.pin_document!(document)

    get root_path
    assert_response :success
    assert_select "#home_pinned_stack .pinned-stack__card", count: 1
    assert_select "#pin_#{pin.id} .pinned-stack__folder", text: "#{pin.pinnable.parent_folder_name}/"
    assert_select "#pin_#{pin.id} .pinned-stack__title", text: document.display_name
    assert_select "#pin_#{pin.id} .pinned-stack__missing-badge", count: 0

    File.delete(file.path)
    get root_path
    assert_response :success
    assert_select "#pin_#{pin.id} .pinned-stack__card--missing, #pin_#{pin.id}.pinned-stack__card--missing"
    assert_select "#pin_#{pin.id} .pinned-stack__missing-badge", text: "Missing"
    assert_select "#pin_#{pin.id} .pinned-stack__unpin"

    get documents_path
    assert_response :success
    assert_select "#home_pinned_stack", count: 0
  end
end
